import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/app/services.dart';
import 'package:sentorr/downloads/manager.dart';
import 'package:sentorr/downloads/models.dart';
import 'package:sentorr/following/auto_downloads.dart';
import 'package:sentorr/imdb/models.dart';
import 'package:sentorr/library/download_place.dart';
import 'package:sentorr/library/download_review.dart';
import 'package:sentorr/library/models.dart';
import 'package:sentorr/library/notifier.dart';
import 'package:sentorr/library/planner.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/player/torrent_search.dart';
import 'package:sentorr/settings/models.dart';
import 'package:sentorr/sync/payload.dart';
import 'package:sentorr/ui/components/buttons.dart';
import 'package:sentorr/ui/components/remote/remote.dart';
import 'package:sentorr/ui/pages/download_review/review_host.dart';
import 'package:sentorr/ui/pages/downloads/change_torrent_dialog.dart';
import 'package:sentorr/ui/pages/downloads/downloads_page.dart';
import 'package:sentorr/ui/shared/title_route.dart';

import '../support/fake_collections.dart';
import '../support/fake_following.dart';
import '../support/fake_history.dart';
import '../support/fake_imdb.dart';
import '../support/fake_library.dart';
import '../support/fake_planner.dart';
import '../support/fake_queue.dart';
import '../support/fake_search.dart';
import '../support/fake_sync.dart';
import '../support/fake_torrents.dart';
import '../support/tv.dart';

final _series = fakeTitle(2, series: true);

PlaybackItem _episode(int n) => PlaybackItem(
  title: ImdbTitle(id: 'tt91$n', title: 'Episode $n'),
  series: _series,
  season: 1,
  episode: n,
);

DownloadItem _download(int n, DownloadStatus status, {int done = 50}) =>
    DownloadItem(
      id: 'd$n',
      job: TorrentDownloadJob(
        title: 'd$n',
        magnet: Uri.parse('magnet:?xt=urn:btih:d$n'),
        destinationDirectory: '/downloads',
      ),
      status: status,
      files: [
        DownloadFileProgress(0, 'x.mkv', 100 * 1024 * 1024, done * 1024 * 1024),
      ],
    );

List<DownloadItem> _moving(Iterable<int> all, {int done = 50}) => [
  for (final n in all) _download(n, DownloadStatus.downloading, done: done),
];

typedef _Tv = ({
  ProviderContainer container,
  StreamController<List<DownloadItem>> changes,
  FakeQueue queue,
});

/// The page with [episodes] in the library, each on download `d<n>`.
Future<_Tv> _pump(
  WidgetTester tester,
  Iterable<int> episodes,
  List<DownloadItem>? downloads, {
  FakeSearch? search,
  Widget page = const DownloadsPage(),
  PlaybackItem Function(int n) itemOf = _episode,
  LibraryOrigin origin = LibraryOrigin.manual,
  List<Override> others = const [],
}) async {
  await loadTvFonts();
  final root = Directory.systemTemp.createTempSync('sentorr-tv-');
  addTearDown(() => root.deleteSync(recursive: true));
  final changes = StreamController<List<DownloadItem>>.broadcast();
  addTearDown(changes.close);
  final queue = FakeQueue(root, downloads ?? const []);
  final container = ProviderContainer(
    overrides: [
      initialSettingsProvider.overrideWithValue(const AppSettings()),
      ...followedSeriesOverrides(),
      ...watchHistoryOverrides(),
      ...libraryOverrides([
        for (final n in episodes)
          LibraryEntry(
            item: itemOf(n),
            origin: origin,
            downloadId: 'd$n',
            release: fakeRelease(n),
            fileIndex: 0,
            path: (File(
              '${root.path}/$n.mkv',
            )..writeAsStringSync('fixture')).path,
            addedAt: DateTime(2026),
          ),
      ]),
      imdbRepositoryProvider.overrideWithValue(
        FakeImdbRepository(
          seasons: {
            _series.id: [1],
          },
          episodes: {
            '${_series.id}/1': [
              for (final n in [1, 2, 3])
                ImdbEpisode(
                  title: _episode(n).title,
                  seasonNumber: 1,
                  episodeNumber: n,
                  releaseDate: const ImdbDate(year: 2024, month: 1, day: 1),
                ),
            ],
          },
        ),
      ),
      torrentSearchProvider.overrideWithValue((search ?? FakeSearch()).call),
      downloadPlannerProvider.overrideWithValue(FakePlanner()),
      downloadsProvider.overrideWith((ref) async* {
        if (downloads != null) yield downloads;
        yield* changes.stream;
      }),
      downloadQueueProvider.overrideWithValue(queue),
      downloadsDirectoryProvider.overrideWithValue(root.path),
      if (others.isEmpty) ...syncOverrides() else ...others,
    ],
  );
  addTearDown(container.dispose);
  await pumpTv(tester, DownloadReviewHost(child: page), container: container);
  return (container: container, changes: changes, queue: queue);
}

Future<void> _back(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await settleTv(tester);
}

Matcher _row(int n) => startsWith('Play Title 2 S1 E$n,');

void main() {
  testWidgets('starts on the first thing listed and reaches everything', (
    tester,
  ) async {
    await _pump(tester, [1, 2], _moving([1, 2]));
    expect(focusedLabel(), startsWith('More info about'));
    await press(tester, Remote.down);
    expect(focusedLabel(), _row(1));
    await expectRemoteReachesAll(tester);
  });

  testWidgets('Right enters the actions of a row and Left leaves them', (
    tester,
  ) async {
    final tv = await _pump(tester, [1, 2], _moving([1, 2]));
    await press(tester, Remote.down);
    final row = focusedLabel();
    await press(tester, Remote.right);
    expect(focusedLabel(), 'Pause download');
    await press(tester, Remote.select);
    expect(tv.queue.paused, ['d1']);
    await press(tester, Remote.left);
    expect(focusedLabel(), row);
    await press(tester, Remote.right, times: 4);
    expect(focusedLabel(), 'More info');
    await press(tester, Remote.select);
    expect(
      (tv.container.read(openRoutesProvider).single as TitleRoute).episodeId,
      _episode(1).id,
    );
  });

  testWidgets('focus stays on a download as others come and progress', (
    tester,
  ) async {
    final tv = await _pump(tester, [2, 3], _moving([2, 3]));
    await press(tester, Remote.down, times: 2);
    expect(focusedLabel(), _row(3));
    await press(tester, Remote.right);
    expect(focusedLabel(), 'Pause download');
    final focused = FocusManager.instance.primaryFocus;
    // One is added above it.
    tv.container
        .read(libraryProvider.notifier)
        .add(
          LibraryEntry(
            item: _episode(1),
            downloadId: 'd1',
            release: fakeRelease(1),
            fileIndex: 0,
            path: '/nowhere/1.mkv',
            addedAt: DateTime(2026),
          ),
        );
    tv.changes.add(_moving([1, 2, 3], done: 60));
    await settleTv(tester);
    expect(FocusManager.instance.primaryFocus, focused);
    expectFocusVisible();
    await press(tester, Remote.select);
    expect(tv.queue.paused, ['d3']);
    // Paused, the same button resumes it.
    tv.changes.add([
      ..._moving([1, 2]),
      _download(3, DownloadStatus.paused),
    ]);
    await settleTv(tester);
    expect(focusedLabel(), 'Resume download');
    await press(tester, Remote.left);
    expect(focusedLabel(), _row(3));
  });

  testWidgets('focus goes to a neighbour, not an action of it', (tester) async {
    final tv = await _pump(tester, [1, 2, 3], _moving([1, 2, 3]));
    await press(tester, Remote.down, times: 2);
    await press(tester, Remote.right, times: 3);
    expect(focusedLabel(), 'Cancel download');
    // Finished, it moves to the other tab.
    tv.changes.add([
      ..._moving([1, 3]),
      _download(2, DownloadStatus.completed, done: 100),
    ]);
    await settleTv(tester);
    expect(focusedLabel(), _row(3));
    expectFocusVisible();
    await press(tester, Remote.select);
    expect(tv.queue.cancelled, isEmpty);
  });

  testWidgets('an action that goes leaves focus on its row', (tester) async {
    final tv = await _pump(tester, [1], _moving([1]));
    await press(tester, Remote.down);
    await press(tester, Remote.right, times: 2);
    expect(focusedLabel(), 'Change torrent');
    tv.changes.add([_download(1, DownloadStatus.seeding, done: 100)]);
    await settleTv(tester);
    // Finished: with nothing else ongoing, focus is on the tabs.
    expectFocusVisible();
    expect(focusedLabel(), startsWith('Ongoing'));
  });

  testWidgets('late downloads take focus from the tabs only untouched', (
    tester,
  ) async {
    final tv = await _pump(tester, const [], const []);
    expect(focusedLabel(), startsWith('Ongoing'));
    await press(tester, Remote.right);
    expect(focusedLabel(), startsWith('Complete'));
    tv.container
        .read(libraryProvider.notifier)
        .add(
          LibraryEntry(
            item: _episode(1),
            downloadId: 'd1',
            release: fakeRelease(1),
            fileIndex: 0,
            path: '/nowhere/1.mkv',
            addedAt: DateTime(2026),
          ),
        );
    tv.changes.add(_moving([1]));
    await settleTv(tester);
    expect(focusedLabel(), startsWith('Complete'));
  });

  testWidgets('finished downloads have no folder to open', (tester) async {
    await _pump(
      tester,
      [1, 2],
      [
        for (final n in [1, 2])
          _download(n, DownloadStatus.completed, done: 100),
      ],
    );
    expect(find.text('Open folder'), findsNothing);
    expect(find.byTooltip('Show in folder'), findsNothing);
    await expectRemoteReachesAll(tester);
  });

  testWidgets('several can be selected and acted on', (tester) async {
    final tv = await _pump(tester, [1, 2, 3], _moving([1, 2, 3]));
    await press(tester, Remote.up);
    for (var i = 0; focusedLabel() != 'Select' && i < 4; i++) {
      await press(tester, Remote.right);
    }
    expect(focusedLabel(), 'Select');
    await press(tester, Remote.select);
    expect(focusedLabel(), 'Done');
    for (
      var i = 0;
      !(focusedLabel()?.startsWith('Select ') ?? false) && i < 4;
      i++
    ) {
      await press(tester, Remote.down);
    }
    expect(focusedLabel(), startsWith('Select '));
    await press(tester, Remote.select);
    expect(find.text('1 selected'), findsOneWidget);
    await press(tester, Remote.down);
    await press(tester, Remote.select);
    expect(find.text('2 selected'), findsOneWidget);
    await expectRemoteReachesAll(tester);
    // The walk ends anywhere; what it ends on is no matter to Back.
    await _back(tester);
    expect(find.text('2 selected'), findsNothing);
    expectFocusVisible();
    expect(tv.queue.cancelled, isEmpty);
  });

  testWidgets('Right goes from a selected row to the bar, Back returns', (
    tester,
  ) async {
    await _pump(tester, [1, 2], _moving([1, 2]));
    await press(tester, Remote.up);
    for (var i = 0; focusedLabel() != 'Select' && i < 4; i++) {
      await press(tester, Remote.right);
    }
    await press(tester, Remote.select);
    for (
      var i = 0;
      !(focusedLabel()?.startsWith('Select ') ?? false) && i < 4;
      i++
    ) {
      await press(tester, Remote.down);
    }
    await press(tester, Remote.select);
    final row = focusedLabel();
    await press(tester, Remote.right);
    expect(focusedLabel(), isNot(row));
    expectFocusVisible();
    await _back(tester);
    expect(focusedLabel(), _row(1));
  });

  testWidgets('a link focuses the download it names', (tester) async {
    final tv = await _pump(tester, [1, 2, 3], _moving([1, 2, 3]));
    tv.container
        .read(downloadsRevealProvider.notifier)
        .show(DownloadedItem(_episode(3).id));
    await settleTv(tester);
    await settleTv(tester);
    expect(focusedLabel(), _row(3));
    expectFocusVisible();
  });

  testWidgets('changing torrent goes from the choice to using it', (
    tester,
  ) async {
    final gate = Completer<void>();
    final search = FakeSearch(
      fallback: [
        fakeRelease(1, name: 'Current'),
        fakeRelease(7, name: 'Another'),
        fakeRelease(8, name: 'Third'),
      ],
    )..gate = gate;
    final tv = await _pump(tester, [1], _moving([1]), search: search);
    final entry = tv.container.read(libraryProvider).single;
    unawaited(askForTorrent(tester.element(find.byType(DownloadsPage)), entry));
    await settleTv(tester);
    expect(focusedLabel(), 'Cancel');
    gate.complete();
    await settleTv(tester);
    expect(focusedLabel(), 'Another');
    await press(tester, Remote.down);
    expect(focusedLabel(), 'Third');
    await press(tester, Remote.select);
    expect(focusedLabel(), 'Use this torrent');
    await press(tester, Remote.select);
    expect(find.byType(ChangeTorrentDialog), findsNothing);
  });

  testWidgets('choices to make and other devices are in reach too', (
    tester,
  ) async {
    final laptop = onlinePeer(
      'Laptop',
      const [],
      downloads: [
        PeerDownload(
          item: PlaybackItem(title: fakeTitle(9)),
          transfer: PeerTransfer.downloading,
          progress: 0.4,
          size: 1 << 30,
        ),
      ],
    );
    final tv = await _pump(
      tester,
      [1],
      _moving([1]),
      others: [
        ...syncOverrides(devices: [laptop.device]),
        laptop.peers,
      ],
    );
    final reviews = tv.container.read(autoDownloadReviewsProvider.notifier);
    for (final n in [5, 6]) {
      reviews.add(AutoDownloadReview(_episode(n), 'No exact match'));
    }
    await settleTv(tester);
    expect(find.text('Review all'), findsOneWidget);
    expect(find.text('Download here too'), findsNothing);
    await expectRemoteReachesAll(tester);
    for (var i = 0; focusedLabel() != 'Dismiss' && i < 20; i++) {
      await press(tester, i.isEven ? Remote.down : Remote.right);
    }
    expect(focusedLabel(), 'Dismiss');
    await press(tester, Remote.select);
    expect(tv.container.read(autoDownloadReviewsProvider), hasLength(1));
    expectFocusVisible();
  });

  testWidgets('smart downloads and their settings are in reach', (
    tester,
  ) async {
    final tv = await _pump(
      tester,
      [1, 2],
      [
        for (final n in [1, 2])
          _download(n, DownloadStatus.completed, done: 100),
      ],
      origin: LibraryOrigin.smart,
    );
    expect(focusedLabel(), contains('Open Settings'));
    await expectRemoteReachesAll(tester);
    expect(find.byTooltip('Keep download'), findsNWidgets(2));
    expect(tv.container.read(downloadsTabProvider), isNull);
  });

  testWidgets('a collection and its movies are in reach', (tester) async {
    PlaybackItem movie(int n) => PlaybackItem(title: fakeTitle(n));
    await _pump(
      tester,
      [31, 32],
      _moving([31, 32]),
      itemOf: movie,
      others: [
        ...syncOverrides(),
        collectionPlaces({'tt31': '2001-01-01', 'tt32': '2002-01-01'}),
      ],
    );
    expect(find.byTooltip('Pause collection'), findsOneWidget);
    await expectRemoteReachesAll(tester);
  });

  group('the download review', () {
    Future<_Tv> open(WidgetTester tester, FakeSearch search) async {
      final tv = await _pump(
        tester,
        const [],
        const [],
        search: search,
        page: Center(
          child: InitialFocus(
            child: SButton(label: 'Page', onPressed: () {}),
          ),
        ),
      );
      unawaited(
        tv.container.read(downloadReviewsProvider.notifier).review([
          for (final n in [1, 2, 3]) _episode(n),
        ], show: true),
      );
      await settleTv(tester);
      return tv;
    }

    testWidgets('starts on Download, and lists each episode', (tester) async {
      await open(tester, FakeSearch());
      expect(focusedLabel(), startsWith('Download'));
      await expectRemoteReachesAll(tester);
    });

    testWidgets('waits on Cancel while searching', (tester) async {
      final gate = Completer<void>();
      final tv = await open(tester, FakeSearch()..gate = gate);
      expect(focusedLabel(), 'Cancel');
      gate.complete();
      await settleTv(tester);
      expect(focusedLabel(), startsWith('Download'));
      await _back(tester);
      expect(tv.container.read(downloadReviewsProvider), isEmpty);
    });

    testWidgets('Back leaves an open episode for its row, then the review', (
      tester,
    ) async {
      final tv = await open(
        tester,
        FakeSearch(
          fallback: [
            fakeRelease(1, name: 'One'),
            fakeRelease(2, name: 'Two', resolution: 720),
          ],
        ),
      );
      await press(tester, Remote.up);
      final row = focusedLabel();
      await press(tester, Remote.select);
      expect(focusedLabel(), 'One');
      await press(tester, Remote.down);
      await press(tester, Remote.select);
      expect(focusedLabel(), 'Done');
      await _back(tester);
      expect(focusedLabel(), startsWith(row!.split(',').first));
      expect(tv.container.read(downloadReviewsProvider), hasLength(1));
      await _back(tester);
      expect(tv.container.read(downloadReviewsProvider), isEmpty);
    });
  });
}
