import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sentorr/discord/ipc.dart';

/// A stand-in for the Discord client on a Unix socket.
class _FakeDiscord {
  _FakeDiscord(this.server) {
    server.listen((socket) {
      _socket = socket;
      socket.listen((data) {
        _bytes.addAll(data);
        _parse();
      });
    });
  }

  final ServerSocket server;
  Socket? _socket;
  final _bytes = <int>[];
  final received = StreamController<(int, Map<String, Object?>)>();

  void _parse() {
    while (_bytes.length >= 8) {
      final header = ByteData.sublistView(
        Uint8List.fromList(_bytes.sublist(0, 8)),
      );
      final length = header.getUint32(4, Endian.little);
      if (_bytes.length < 8 + length) return;
      final body = utf8.decode(_bytes.sublist(8, 8 + length));
      _bytes.removeRange(0, 8 + length);
      received.add((
        header.getUint32(0, Endian.little),
        (jsonDecode(body) as Map).cast<String, Object?>(),
      ));
    }
  }

  void send(int op, Map<String, Object?> payload) {
    final body = utf8.encode(jsonEncode(payload));
    final header = ByteData(8)
      ..setUint32(0, op, Endian.little)
      ..setUint32(4, body.length, Endian.little);
    _socket!.add([...header.buffer.asUint8List(), ...body]);
  }
}

void main() {
  late Directory dir;
  late _FakeDiscord discord;
  late String path;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('discord');
    path = p.join(dir.path, 'discord-ipc-0');
    discord = _FakeDiscord(
      await ServerSocket.bind(
        InternetAddress(path, type: InternetAddressType.unix),
        0,
      ),
    );
  });
  tearDown(() async {
    await discord.server.close();
    await dir.delete(recursive: true);
  });

  test('handshakes, answers pings and sets the activity', () async {
    final frames = StreamIterator(discord.received.stream);
    final connecting = DiscordIpc.connect('123', paths: [path]);
    expect(await frames.moveNext(), isTrue);
    expect(frames.current.$1, 0);
    expect(frames.current.$2, {'v': 1, 'client_id': '123'});
    discord.send(1, {'cmd': 'DISPATCH', 'evt': 'READY'});
    final ipc = (await connecting)!;

    final setting = ipc.setActivity({'type': 3, 'details': 'Severance'});
    expect(await frames.moveNext(), isTrue);
    final (op, frame) = frames.current;
    expect(op, 1);
    expect(frame['cmd'], 'SET_ACTIVITY');
    expect((frame['args'] as Map)['activity'], {
      'type': 3,
      'details': 'Severance',
    });
    discord.send(3, {'n': 1});
    expect(await frames.moveNext(), isTrue);
    expect(frames.current.$1, 4);
    expect(frames.current.$2, {'n': 1});
    discord.send(1, {'cmd': 'SET_ACTIVITY', 'nonce': frame['nonce']});
    await setting;

    final refused = ipc.setActivity(null);
    await frames.moveNext();
    discord.send(1, {
      'evt': 'ERROR',
      'data': {'message': 'bad'},
    });
    await expectLater(refused, throwsA(isA<DiscordIpcException>()));
    await ipc.close();
  }, skip: Platform.isWindows);

  test('a refused handshake gives no connection', () async {
    final frames = StreamIterator(discord.received.stream);
    final connecting = DiscordIpc.connect('bad', paths: [path]);
    await frames.moveNext();
    discord.send(2, {'code': 4000, 'message': 'Invalid Client ID'});
    expect(await connecting, isNull);
  }, skip: Platform.isWindows);

  test('an oversized frame gives no connection', () async {
    final frames = StreamIterator(discord.received.stream);
    final connecting = DiscordIpc.connect('123', paths: [path]);
    await frames.moveNext();
    final header = ByteData(8)
      ..setUint32(0, 1, Endian.little)
      ..setUint32(4, 0xFFFFFFF0, Endian.little);
    discord._socket!.add(header.buffer.asUint8List());
    // Refused at once rather than after the read timeout.
    expect(await connecting.timeout(const Duration(seconds: 2)), isNull);
  }, skip: Platform.isWindows);
}
