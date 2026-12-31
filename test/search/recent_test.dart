import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/search/recent.dart';
import 'package:sentorr/shared/persistence/json_file_store.dart';

void main() {
  late Directory folder;
  late File file;

  setUp(() async {
    folder = await Directory.systemTemp.createTemp('sentorr-recent-');
    file = File('${folder.path}/recent.json');
  });
  tearDown(() => folder.delete(recursive: true));

  ProviderContainer open() {
    final container = ProviderContainer(
      overrides: [
        recentSearchesStoreProvider.overrideWithValue(JsonFileStore(file)),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  test('the latest lead, once each, and survive a restart', () async {
    final recent = open().read(recentSearchesProvider.notifier);
    for (final term in ['dune', 'alien', ' Dune ', '', 'tt0816692']) {
      await recent.add(term);
    }
    final again = open()..read(recentSearchesProvider);
    await again.read(recentSearchesProvider.notifier).add('heat');
    expect(again.read(recentSearchesProvider), ['heat', 'Dune', 'alien']);
  });

  test('only so many are kept', () async {
    final container = open();
    for (var i = 0; i < 20; i++) {
      await container.read(recentSearchesProvider.notifier).add('title $i');
    }
    expect(
      container.read(recentSearchesProvider),
      hasLength(RecentSearches.limit),
    );
  });

  test('clearing leaves nothing on disk', () async {
    final container = open();
    final recent = container.read(recentSearchesProvider.notifier);
    await recent.add('dune');
    await recent.add('alien');
    await recent.clear();
    expect(container.read(recentSearchesProvider), isEmpty);
    expect(folder.listSync(), isEmpty);
  });
}
