import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;

import 'ipc_channel.dart';

final _log = Logger('sentorr.discord');

const _maxFrame = 1 << 20;

/// Frame opcodes of Discord's local RPC protocol.
enum _Op { handshake, frame, close, ping, pong }

class DiscordIpcException implements Exception {
  const DiscordIpcException(this.message);
  final String message;
  @override
  String toString() => 'DiscordIpcException: $message';
}

/// A connection to the Discord client running on this machine. Each frame
/// is an opcode and a length, both little-endian 32-bit, then JSON. Calls
/// run one at a time and each waits for its reply, which keeps a Windows
/// pipe from ever having a read and a write pending together.
class DiscordIpc {
  DiscordIpc._(this._channel);

  final IpcChannel _channel;
  Future<void> _queue = Future.value();
  var _nonce = 0;

  /// Connects and handshakes as [clientId], or null when Discord is not
  /// running or refuses the client.
  static Future<DiscordIpc?> connect(
    String clientId, {
    @visibleForTesting Iterable<String>? paths,
  }) async {
    final candidates = paths ?? discordIpcPaths();
    if (candidates.isEmpty) _log.fine('No Discord socket found');
    for (final path in candidates) {
      final channel = await IpcChannel.open(path);
      if (channel == null) continue;
      final ipc = DiscordIpc._(channel);
      try {
        await ipc._send(_Op.handshake, {'v': 1, 'client_id': clientId});
        final ready = await ipc._receive();
        if (ready['evt'] == 'READY') return ipc;
      } catch (error) {
        _log.info('Discord handshake failed on $path', error);
      }
      await ipc.close();
    }
    return null;
  }

  /// Shows [activity] on the user's profile, or clears it when null.
  Future<void> setActivity(Map<String, Object?>? activity) => _serial(() async {
    await _send(_Op.frame, {
      'cmd': 'SET_ACTIVITY',
      'args': {'pid': pid, 'activity': activity},
      'nonce': '${++_nonce}',
    });
    final reply = await _receive();
    if (reply['evt'] == 'ERROR') {
      final data = reply['data'];
      throw DiscordIpcException(
        data is Map ? '${data['message']}' : 'Activity refused',
      );
    }
  });

  Future<void> close() => _channel.close();

  Future<T> _serial<T>(Future<T> Function() call) {
    final result = _queue.then((_) => call());
    _queue = result.then<void>((_) {}, onError: (_) {});
    return result;
  }

  Future<void> _send(_Op op, Map<String, Object?> payload) {
    final body = utf8.encode(jsonEncode(payload));
    final header = ByteData(8)
      ..setUint32(0, op.index, Endian.little)
      ..setUint32(4, body.length, Endian.little);
    return _channel.write([...header.buffer.asUint8List(), ...body]);
  }

  /// The next reply, answering pings on the way.
  Future<Map<String, Object?>> _receive() async {
    while (true) {
      final header = ByteData.sublistView(await _channel.read(8));
      final op = header.getUint32(0, Endian.little);
      final length = header.getUint32(4, Endian.little);
      // Replies are small JSON; anything larger means the stream is out of
      // step, and reading it would buffer without bound.
      if (length > _maxFrame) {
        throw DiscordIpcException('Frame of $length bytes refused');
      }
      final body = utf8.decode(await _channel.read(length));
      final payload = (jsonDecode(body) as Map).cast<String, Object?>();
      if (op == _Op.ping.index) {
        await _send(_Op.pong, payload);
      } else if (op == _Op.close.index) {
        throw DiscordIpcException('${payload['message'] ?? 'Closed'}');
      } else {
        return payload;
      }
    }
  }
}

/// Where Discord may listen, most likely first: numbered named pipes on
/// Windows and numbered sockets in the temporary folder elsewhere,
/// including those of Flatpak and Snap installs.
@visibleForTesting
List<String> discordIpcPaths({Map<String, String>? environment}) {
  const slots = 10;
  if (Platform.isWindows) {
    return [for (var i = 0; i < slots; i++) '\\\\?\\pipe\\discord-ipc-$i'];
  }
  final env = environment ?? Platform.environment;
  final bases = Platform.isMacOS
      ? _macTempFolders()
      : [
          env['XDG_RUNTIME_DIR'] ??
              env['TMPDIR'] ??
              env['TMP'] ??
              env['TEMP'] ??
              '/tmp',
        ];
  const folders = [
    '',
    'app/com.discordapp.Discord',
    'app/com.discordapp.DiscordCanary',
    'snap.discord',
    'snap.discord-canary',
    '.flatpak/dev.vencord.Vesktop/xdg-run',
  ];
  return [
    for (final base in bases)
      for (final folder in folders)
        for (var i = 0; i < slots; i++)
          if (FileSystemEntity.typeSync(
                p.join(base, folder, 'discord-ipc-$i'),
              ) !=
              FileSystemEntityType.notFound)
            p.join(base, folder, 'discord-ipc-$i'),
  ];
}

/// The sandbox hides the user's real temporary folder, where Discord puts
/// its socket, behind a container one. The real one is the `T` folder in
/// the user's own `/private/var/folders/xx/yyyy`; only ours is readable.
List<String> _macTempFolders() {
  final found = [?Platform.environment['TMPDIR']];
  try {
    for (final shard in Directory('/private/var/folders').listSync()) {
      try {
        for (final user in Directory(shard.path).listSync()) {
          final temp = p.join(user.path, 'T');
          if (Directory(temp).existsSync()) found.add(temp);
        }
      } on FileSystemException {
        // Another user's folder.
      }
    }
  } on FileSystemException catch (error) {
    // Not allowed outside the container; the TMPDIR guess remains.
    _log.fine('Could not list temporary folders', error);
  }
  return found;
}
