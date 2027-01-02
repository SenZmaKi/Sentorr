import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/downloads/manager.dart';
import 'package:sentorr/home/downloaded.dart';
import 'package:sentorr/library/models.dart';
import 'package:sentorr/lists/models.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/sync/elsewhere.dart';
import 'package:sentorr/sync/payload.dart';
import 'package:sentorr/watching/models.dart';

import '../support/fake_collections.dart';
import '../support/fake_following.dart';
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
        ...followedSeriesOverrides(),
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

  test('a series is offered where Continue watching picks it up', () async {
    final root = await Directory.systemTemp.createTemp('spotlight');
    addTearDown(() => root.delete(recursive: true));
    final show = fakeTitle(2, series: true);
    PlaybackItem item(int n) => PlaybackItem(
      title: fakeTitle(20 + n),
      series: show,
      season: 1,
      episode: n,
    );
    OfflinePick pick(int reached, double progress, List<int> downloaded) {
      const hour = Duration(hours: 1);
      final c = ProviderContainer(
        overrides: [
          ...libraryOverrides([
            for (final n in downloaded)
              LibraryEntry(
                item: item(n),
                downloadId: 'd$n',
                release: fakeRelease(n),
                fileIndex: 0,
                path: (File('${root.path}/$n.mkv')..createSync()).path,
                addedAt: DateTime(2026, 1, n),
              ),
          ]),
          // The oldest viewing was not finished, and does not count.
          ...watchHistoryOverrides([
            WatchEntry.of(
              item(reached),
              position: hour * progress,
              duration: hour,
              at: DateTime(2026, 2, 2),
            ),
            WatchEntry.of(
              item(1),
              position: hour * .5,
              duration: hour,
              at: DateTime(2026, 2),
            ),
          ]),
          ...followedSeriesOverrides([
            following(show, episode: reached, progress: progress),
          ]),
          ...watchListsOverrides(),
          downloadsProvider.overrideWith((ref) => Stream.value(const [])),
          collectionPlaces(const {}),
        ],
      );
      addTearDown(c.dispose);
      return c.read(offlineSpotlightProvider).single;
    }

    expect(pick(3, .4, [1, 2, 3, 4]).next.item.episode, 3);
    expect(pick(3, 1, [1, 2, 3, 4]).next.item.episode, 4);
    // The one left partway is not here, but the one after it is.
    expect(pick(3, .4, [1, 2, 4]).next.item.episode, 4);
    final seen = pick(3, 1, [1, 2]);
    expect(seen.next.item.episode, 1);
    expect(seen.replay, isTrue);
  });

  test('what paired devices finished is offered once, minus our own', () {
    Elsewhere at(String device, int n) => Elsewhere.finished(
      device,
      device,
      PeerMedia(
        item: PlaybackItem(title: fakeTitle(n)),
        size: 100,
        name: '$n.mkv',
        release: fakeRelease(n),
        fileIndex: 0,
      ),
    );
    final c = ProviderContainer(
      overrides: [
        ...libraryOverrides(),
        downloadsProvider.overrideWith((ref) => Stream.value(const [])),
        elsewhereProvider.overrideWithValue([
          (id: 'desk', name: 'Desk', kind: null, items: [at('Desk', 1)]),
          (id: 'laptop', name: 'Laptop', kind: null, items: [at('Laptop', 1)]),
        ]),
      ],
    );
    addTearDown(c.dispose);
    final nearby = c.read(nearbyDownloadsProvider).single;
    expect((nearby.device, nearby.item.id), ('Desk', 'tt1'));
  });
}
