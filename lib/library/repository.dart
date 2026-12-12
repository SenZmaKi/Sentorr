import 'dart:convert';
import 'dart:io';

import 'package:logging/logging.dart';

import '../shared/persistence/json_file_store.dart';
import 'models.dart';

final _log = Logger('sentorr.library.repository');

class LibraryRepository {
  LibraryRepository(this.store);
  final JsonFileStore store;

  /// A library whose JSON parses but is not one is kept aside as corrupt
  /// and read from its backup instead, so the next save cannot overwrite
  /// the backup with an empty library. Unreadable entries are skipped, and
  /// the file holding them is preserved first.
  Future<List<LibraryEntry>> load() async {
    final json = await store.read();
    if (json == null) return [];
    final listed = json['entries'];
    final List<Object?> entries;
    if (listed is List) {
      entries = listed;
    } else {
      _log.warning('Library has no entries list; recovering its backup');
      await _setAside();
      entries = await _backupEntries() ?? const [];
    }
    final loaded = [...entries.map(LibraryEntry.fromJson).nonNulls];
    if (loaded.length < entries.length) {
      _log.warning(
        'Skipped ${entries.length - loaded.length} unreadable library entries',
      );
      await _preserve();
    }
    return loaded;
  }

  /// Moves the primary file aside, as the store does with unparsable JSON.
  Future<void> _setAside() async {
    final file = store.file;
    final aside =
        '${file.path}.${DateTime.now().microsecondsSinceEpoch}.corrupt';
    try {
      if (await file.exists()) await file.rename(aside);
      _log.warning('Kept the damaged library at $aside');
    } on FileSystemException catch (error) {
      _log.warning('Could not keep the damaged library aside', error);
    }
  }

  Future<List<Object?>?> _backupEntries() async {
    try {
      if (!await store.backup.exists()) {
        _log.warning('No library backup to recover; starting empty');
        return null;
      }
      final backup = jsonDecode(await store.backup.readAsString());
      final entries = backup is Map<String, dynamic> ? backup['entries'] : null;
      if (entries is List) {
        _log.info('Recovered the library from its backup');
        return entries;
      }
      _log.warning('The library backup has no entries list either');
    } on Object catch (error) {
      _log.warning('Could not read the library backup', error);
    }
    return null;
  }

  /// Copies what was read, before a save drops its unreadable entries.
  Future<void> _preserve() async {
    final kept =
        '${store.file.path}.${DateTime.now().microsecondsSinceEpoch}.rejected';
    try {
      for (final source in [store.file, store.backup]) {
        if (!await source.exists()) continue;
        await source.copy(kept);
        _log.warning('Kept the library with unreadable entries at $kept');
        return;
      }
    } on FileSystemException catch (error) {
      _log.warning('Could not keep the unreadable library entries', error);
    }
  }

  Future<void> save(List<LibraryEntry> entries) => store.write({
    'version': 1,
    'entries': [for (final e in entries) e.toJson()],
  });
}
