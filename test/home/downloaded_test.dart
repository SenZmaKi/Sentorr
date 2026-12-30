import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/downloads/manager.dart';
import 'package:sentorr/home/downloaded.dart';
import 'package:sentorr/library/models.dart';
import 'package:sentorr/lists/models.dart';
import 'package:sentorr/player/models.dart';

import '../support/fake_collections.dart';
import '../support/fake_history.dart';
import '../support/fake_imdb.dart';
import '../support/fake_library.dart';
import '../support/fake_lists.dart';
import '../support/fake_torrents.dart';

void main() {
  test('a collection takes one offline slide, on its next film', () async {
    final root = await Directory.systemTemp.createTemp('spotlight');
    addTearDown(() => root.delete(recursive: true));
    LibraryEntry entry(int n) => LibraryEntry(
      item: PlaybackItem(title: fakeTitle(n)),
      downloadId: 'd$n',
      release: fakeRelease(n),
      fileIndex: 0,
      path: (File('${root.path}/$n.mkv')..createSync()).path,
      addedAt: DateTime(2026, 1, 10 - n),
    );
    final c = ProviderContainer(
      overrides: [
        ...libraryOverrides([for (var n = 1; n <= 4; n++) entry(n)]),
        ...watchHistoryOverrides(),
        ...watchListsOverrides([
          ListEntry(
            title: fakeTitle(3),
            status: WatchStatus.completed,
            updatedAt: DateTime(2026),
          ),
        ]),
        downloadsProvider.overrideWith((ref) => Stream.value(const [])),
        collectionPlaces({
          'tt3': '2003-01-01',
          'tt1': '2006-01-01',
          'tt4': '2007-01-01',
        }),
      ],
    );
    addTearDown(c.dispose);
    final sub = c.listen(offlineSpotlightProvider, (_, _) {});
    addTearDown(sub.close);
    // tt3 is first but seen.
    expect(
      [for (final p in c.read(offlineSpotlightProvider)) (p.show.id, p.count)],
      [('tt1', 3), ('tt2', 1)],
    );
  });
}
