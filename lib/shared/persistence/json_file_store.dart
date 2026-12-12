import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:logging/logging.dart';

final _log = Logger('sentorr.persistence');

/// One writer per file. Failed saves do not poison subsequent operations.
class JsonFileStore {
  JsonFileStore(this.file);
  final File file;
  Future<void> _tail = Future.value();

  /// Shared by every store, so two stores opened on one file never write
  /// the same temporary file.
  static int _sequence = 0;
  String? _pending;
  final _waiters = <Completer<void>>[];
  bool _running = false;
  Future<void> get flushed => _tail;

  /// The version before the latest save, read when the latest is corrupt.
  File get backup => File('${file.path}.bak');

  Future<Map<String, dynamic>?> read() async {
    await _tail;
    try {
      if (await file.exists()) return _decode(await file.readAsBytes());
    } on FormatException catch (error, stack) {
      _log.warning('Corrupt ${file.path}', error, stack);
      try {
        await file.rename(
          '${file.path}.${DateTime.now().microsecondsSinceEpoch}.corrupt',
        );
      } on FileSystemException catch (error) {
        // Still recover from the backup; the next save replaces the file.
        _log.warning('Could not preserve corrupt ${file.path}', error);
      }
    }
    try {
      if (!await backup.exists()) return null;
      final value = _decode(await backup.readAsBytes());
      _log.info('Recovered ${file.path} from its backup');
      return value;
    } on FormatException catch (error, stack) {
      _log.warning('Backup of ${file.path} is corrupt too', error, stack);
      return null;
    }
  }

  /// Invalid UTF-8, as a torn write can leave, is a [FormatException]
  /// here; `readAsString` would report it as a [FileSystemException].
  static Map<String, dynamic> _decode(List<int> bytes) {
    final value = jsonDecode(utf8.decode(bytes));
    if (value is! Map<String, dynamic>) {
      throw const FormatException('Expected a JSON object');
    }
    return value;
  }

  /// Removes the file and its [backup] once queued saves land, so a later
  /// [read] cannot recover what was deliberately cleared.
  Future<void> delete() async {
    await _tail;
    for (final target in [file, backup]) {
      if (await target.exists()) await target.delete();
    }
  }

  Future<void> write(Map<String, dynamic> value) {
    final contents = '${const JsonEncoder.withIndent('  ').convert(value)}\n';
    final done = Completer<void>();
    _pending = contents;
    _waiters.add(done);
    if (!_running) {
      _running = true;
      _tail = Future<void>.microtask(_drain);
    }
    return done.future;
  }

  Future<void> _drain() async {
    while (_pending != null) {
      final contents = _pending!;
      final waiters = List<Completer<void>>.of(_waiters);
      _pending = null;
      _waiters.clear();
      try {
        await replace(contents);
        for (final waiter in waiters) {
          waiter.complete();
        }
      } catch (error, stack) {
        _log.warning('Could not save ${file.path}', error, stack);
        for (final waiter in waiters) {
          waiter.completeError(error, stack);
        }
      }
    }
    _running = false;
  }

  /// Atomically replaces the file, keeping the previous one as [backup];
  /// queued snapshots share this durable boundary.
  Future<void> replace(String contents) async {
    await file.parent.create(recursive: true);
    final temporary = File('${file.path}.${_sequence++}.tmp');
    try {
      await temporary.writeAsString(contents, flush: true);
      // The file stays in place throughout; a torn copy only costs the
      // backup, which the next save rewrites.
      if (await file.exists()) await file.copy(backup.path);
      await temporary.rename(file.path);
    } finally {
      if (await temporary.exists()) await temporary.delete();
    }
  }
}
