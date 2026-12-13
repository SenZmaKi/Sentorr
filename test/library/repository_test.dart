import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/library/repository.dart';
import 'package:sentorr/shared/persistence/json_file_store.dart';

import '../support/library_entry.dart' show entry, episode;

void main() {
  late Directory root;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('sentorr-library-repo-');
  });
  tearDown(() => root.delete(recursive: true));

  test('a library without an entries list recovers its backup', () async {
    final file = File('${root.path}/library.json');
    final saved = entry(episode());
    await File('${file.path}.bak').writeAsString(
      jsonEncode({
        'version': 1,
        'entries': [saved.toJson()],
      }),
    );
    await file.writeAsString('{"version": 1, "entries": 5}');
    final repository = LibraryRepository(JsonFileStore(file));
    final loaded = await repository.load();
    expect(loaded.single.id, saved.id);
    final aside = root.listSync().where((f) => f.path.endsWith('.corrupt'));
    expect(aside, hasLength(1));
    // Saving again keeps the backup the library was recovered from.
    await repository.save(loaded);
    expect(
      jsonDecode(await File('${file.path}.bak').readAsString())['entries'],
      hasLength(1),
    );
  });
}
