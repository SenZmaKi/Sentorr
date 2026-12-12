import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:logging/logging.dart';

final _log = Logger('sentorr.discord');

/// A byte stream to Discord: a Unix socket, or a named pipe on Windows.
abstract interface class IpcChannel {
  Future<void> write(List<int> bytes);

  /// Exactly [count] bytes, failing if the other end closes first.
  Future<Uint8List> read(int count);
  Future<void> close();

  static Future<IpcChannel?> open(String path) async {
    try {
      if (Platform.isWindows) {
        return _PipeChannel(await File(path).open(mode: FileMode.write));
      }
      final address = InternetAddress(path, type: InternetAddressType.unix);
      return _SocketChannel(
        await Socket.connect(address, 0).timeout(const Duration(seconds: 2)),
      );
    } catch (error) {
      _log.fine('Could not open $path', error);
      return null;
    }
  }
}

class _SocketChannel implements IpcChannel {
  _SocketChannel(this._socket) {
    _socket.listen(
      (data) {
        _bytes.addAll(data);
        _drain();
      },
      onError: _fail,
      onDone: () => _fail(const SocketException('Discord disconnected')),
      cancelOnError: true,
    );
  }

  final Socket _socket;
  final _bytes = <int>[];
  ({int count, Completer<Uint8List> done})? _waiting;
  Object? _error;

  void _drain() {
    final waiting = _waiting;
    if (waiting == null) return;
    if (_bytes.length >= waiting.count) {
      _waiting = null;
      waiting.done.complete(
        Uint8List.fromList(_bytes.sublist(0, waiting.count)),
      );
      _bytes.removeRange(0, waiting.count);
    } else if (_error case final error?) {
      _waiting = null;
      waiting.done.completeError(error);
    }
  }

  void _fail(Object error) {
    _error ??= error;
    _drain();
  }

  @override
  Future<Uint8List> read(int count) {
    final done = Completer<Uint8List>();
    _waiting = (count: count, done: done);
    _drain();
    return done.future.timeout(const Duration(seconds: 10));
  }

  @override
  Future<void> write(List<int> bytes) async {
    if (_error case final error?) throw error;
    _socket.add(bytes);
    await _socket.flush();
  }

  @override
  Future<void> close() async => _socket.destroy();
}

class _PipeChannel implements IpcChannel {
  _PipeChannel(this._file);

  final RandomAccessFile _file;

  @override
  Future<Uint8List> read(int count) async {
    final out = BytesBuilder(copy: false);
    while (out.length < count) {
      // As on sockets: a Discord that stops answering must not hold the
      // presence queue forever.
      final chunk = await _file
          .read(count - out.length)
          .timeout(const Duration(seconds: 10));
      if (chunk.isEmpty) {
        throw const FileSystemException('Discord disconnected');
      }
      out.add(chunk);
    }
    return out.takeBytes();
  }

  @override
  Future<void> write(List<int> bytes) async {
    await _file.writeFrom(bytes);
  }

  @override
  Future<void> close() async {
    try {
      await _file.close();
    } catch (_) {}
  }
}
