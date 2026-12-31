import 'dart:io';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/app/services.dart';
import 'package:sentorr/collections/models.dart';
import 'package:sentorr/downloads/manager.dart';
import 'package:sentorr/downloads/models.dart';
import 'package:sentorr/following/auto_downloads.dart';
import 'package:sentorr/imdb/models.dart';
import 'package:sentorr/library/download_review.dart';
import 'package:sentorr/library/models.dart';
import 'package:sentorr/library/notifier.dart';
import 'package:sentorr/library/planner.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/player/torrent_search.dart';
import 'package:sentorr/settings/models.dart';
import 'package:sentorr/ui/components/download_button.dart';
import 'package:sentorr/ui/pages/download_review/review_host.dart';
import 'package:sentorr/ui/pages/download_review/review_row.dart';
import 'package:sentorr/ui/pages/downloads/downloads_page.dart';
import 'package:sentorr/ui/pages/player/episodes_panel.dart';
import 'package:sentorr/ui/components/cards/episode_row.dart';
import 'package:sentorr/ui/pages/player/queue_list.dart';
import 'package:sentorr/ui/components/title_artwork.dart';
import 'package:sentorr/ui/pages/title/title_episodes.dart';
import 'package:sentorr/ui/shared/title_route.dart';
import 'package:sentorr/ui/pages/torrent_picker/torrent_option.dart';
import 'package:sentorr/ui/shared/theme/theme.dart';

import '../support/fake_collections.dart';
import '../support/fake_following.dart';
import '../support/fake_history.dart';
import '../support/fake_imdb.dart';
import '../support/fake_library.dart';
import '../support/fake_lists.dart';
import '../support/fake_sync.dart';
import '../support/fake_planner.dart';
import '../support/fake_queue.dart';
import '../support/fake_search.dart';
import '../support/fake_torrents.dart';

final _series = fakeTitle(2, series: true);
double _width = 1280;
final _movie = fakeTitle(1);

PlaybackItem _episode(int n) => PlaybackItem(
  title: ImdbTitle(id: 'tt91$n', title: 'Episode $n'),
  series: _series,
  season: 1,
  episode: n,
);

LibraryEntry _entry(PlaybackItem item, String download) => LibraryEntry(
  item: item,
  downloadId: download,
  release: fakeRelease(item.id.hashCode & 0xffff),
  fileIndex: 0,
  path: '/downloads/${item.id}.mkv',
  addedAt: DateTime(2026),
);

DownloadItem _download(String id, DownloadStatus status, {int done = 50}) =>
    DownloadItem(
      id: id,
      job: TorrentDownloadJob(
        title: id,
        magnet: Uri.parse('magnet:?xt=urn:btih:$id'),
        destinationDirectory: '/downloads',
      ),
      status: status,
      files: [
        DownloadFileProgress(0, 'x.mkv', 100 * 1024 * 1024, done * 1024 * 1024),
      ],
    );

Future<FakePlanner> _pump(
  WidgetTester tester,
  Widget child, {
  List<LibraryEntry> library = const [],
  List<DownloadItem> downloads = const [],
  Stream<List<DownloadItem>>? downloadStream,
  List<AutoDownloadReview> reviews = const [],
  FakeSearch? search,
  bool reviewMatches = true,
  bool countDown = true,
  List<Override> state = const [],
}) async {
  tester.view.physicalSize = Size(_width, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final root = Directory.systemTemp.createTempSync('sentorr-ui-');
  addTearDown(() => root.deleteSync(recursive: true));
  library = [
    for (final entry in library)
      LibraryEntry.fromJson({
        ...entry.toJson(),
        'path': '${root.path}/${entry.id}.mkv',
      })!,
  ];
  for (final entry in library) {
    File(entry.path).writeAsStringSync('download fixture');
  }
  final planner = FakePlanner();
  final container = ProviderContainer(
    overrides: [
      initialSettingsProvider.overrideWithValue(
        AppSettings(
          downloads: DownloadPreferences(
            reviewMatches: reviewMatches,
            countDown: countDown,
          ),
        ),
      ),
      ...followedSeriesOverrides(),
      ...syncOverrides(),
      ...libraryOverrides(library),
      imdbRepositoryProvider.overrideWithValue(
        FakeImdbRepository(
          seasons: {
            _series.id: [1],
          },
          episodes: {
            '${_series.id}/1': [
              for (final n in [1, 2])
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
      downloadPlannerProvider.overrideWithValue(planner),
      downloadsProvider.overrideWith(
        (ref) => downloadStream ?? Stream.value(downloads),
      ),
      downloadQueueProvider.overrideWithValue(FakeQueue(root, downloads)),
      downloadsDirectoryProvider.overrideWithValue(root.path),
      ...state,
    ],
  );
  addTearDown(container.dispose);
  for (final r in reviews) {
    container.read(autoDownloadReviewsProvider.notifier).add(r);
  }
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: buildSentorrTheme(Brightness.dark),
        home: DownloadReviewHost(child: Scaffold(body: child)),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return planner;
}

/// Pumps past the sheet's motion; a preparing download's ring spins on.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

Future<void> _finishCleanup(WidgetTester tester, {Finder? gone}) async {
  // File futures created by handlers use the widget test's fake async zone.
  // Alternate real I/O and frame pumps until every cleanup stage can settle.
  // [gone] says when that is, as disks are slow under load.
  for (var n = 0; n < (gone == null ? 60 : 1000); n++) {
    if (gone != null && gone.evaluate().isEmpty) break;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('the player lists a movie within its collection', (tester) async {
    final titles = [
      for (final n in [31, 32, 33]) fakeTitle(n),
    ];
    final jumps = <int>[];
    await _pump(
      tester,
      Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: 480,
          child: EpisodesPanel(
            queue: PlayQueue(
              items: [
                for (final t in [...titles, fakeTitle(40)])
                  PlaybackItem(title: t),
              ],
              index: 1,
              kind: QueueKind.collection,
              collection: MovieCollection(
                id: 295,
                name: 'Pirates',
                titles: titles,
                released: {'tt31', 'tt32', 'tt33'},
              ),
            ),
            onJump: jumps.add,
            onClose: () {},
          ),
        ),
      ),
      state: [...watchListsOverrides(), ...watchHistoryOverrides()],
    );
    expect(find.text('Collection'), findsOneWidget);
    expect(find.text('Pirates'), findsOneWidget);
    expect(find.text('Now playing'), findsOneWidget);
    expect(find.byTooltip('Download this collection'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel(RegExp('^Play Title 31')));
    await tester.pumpAndSettle();
    expect(jumps, [0]);
    await tester.scrollUntilVisible(
      find.text('After the collection'),
      100,
      scrollable: find
          .descendant(
            of: find.byType(EpisodesPanel),
            matching: find.byType(Scrollable),
          )
          .last,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('downloaded movies group by collection in both tabs', (
    tester,
  ) async {
    PlaybackItem film(int n) => PlaybackItem(title: fakeTitle(n));
    await _pump(
      tester,
      const DownloadsPage(),
      library: [
        _entry(film(32), 'd32'),
        _entry(film(33), 'd33'),
        _entry(film(31), 'd31'),
        _entry(film(34), 'd34'),
      ],
      downloads: [
        _download('d31', DownloadStatus.completed, done: 100),
        _download('d32', DownloadStatus.completed, done: 100),
        _download('d33', DownloadStatus.paused, done: 50),
        _download('d34', DownloadStatus.completed, done: 100),
      ],
      state: [
        collectionPlaces({
          'tt31': '2003-01-01',
          'tt32': '2006-01-01',
          'tt33': '2007-01-01',
        }),
      ],
    );
    // One left to finish, headed by where the whole collection stands.
    expect(find.text('Pirates'), findsOneWidget);
    expect(find.text('2 of 3 downloaded'), findsOneWidget);
    expect(find.byTooltip('Resume collection'), findsOneWidget);
    expect(find.text('Title 33'), findsOneWidget);

    await tester.tap(find.textContaining('Complete'));
    await tester.pumpAndSettle();
    double top(String text) => tester.getTopLeft(find.text(text)).dy;
    expect(top('Title 34'), lessThan(top('Pirates')));
    expect(top('Pirates'), lessThan(top('Title 31')));
    expect(top('Title 31'), lessThan(top('Title 32')));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a season that cannot be listed shows its queued episodes', (
    tester,
  ) async {
    final jumps = <int>[];
    await _pump(
      tester,
      QueueList(
        queue: PlayQueue(
          items: [
            _episode(1),
            PlaybackItem(
              title: ImdbTitle(id: 'tt77', title: 'Second season'),
              series: _series,
              season: 2,
              episode: 1,
            ),
          ],
          index: 0,
          kind: QueueKind.episodes,
        ),
        season: 2,
        currentKey: GlobalKey(),
        onJump: jumps.add,
      ),
    );
    expect(find.byType(EpisodeRow), findsOneWidget);
    await tester.tap(find.byType(TitleBackdrop));
    await tester.pumpAndSettle();
    expect(jumps, [1]);
  });

  testWidgets('preview and player pickers share live episode download state', (
    tester,
  ) async {
    final changes = StreamController<List<DownloadItem>>();
    addTearDown(changes.close);
    var jumps = 0;
    var browses = 0;
    final panel = EpisodesPanel(
      queue: PlayQueue(
        items: [_episode(1), _episode(2)],
        index: 0,
        kind: QueueKind.episodes,
      ),
      onJump: (_) => jumps++,
      onClose: () {},
      onBrowse: () => browses++,
    );
    // Seed the stream before pumpAndSettle: its preparing ring animates.
    changes.add([_download('d1', DownloadStatus.downloading, done: 25)]);
    final planner = await _pump(
      tester,
      Row(
        children: [
          Expanded(
            child: SingleChildScrollView(
              child: TitleEpisodes(series: _series, seasons: const [1]),
            ),
          ),
          SizedBox(width: 480, child: panel),
        ],
      ),
      library: [_entry(_episode(1), 'd1')],
      downloadStream: changes.stream,
      state: watchHistoryOverrides(),
    );
    expect(find.byTooltip('Downloading · 25%'), findsNWidgets(2));
    final container = ProviderScope.containerOf(
      tester.element(find.byType(EpisodesPanel)),
    );
    for (final status in [
      DownloadStatus.paused,
      DownloadStatus.failed,
      DownloadStatus.completed,
    ]) {
      changes.add([
        _download(
          'd1',
          status,
          done: status == DownloadStatus.completed ? 100 : 25,
        ),
      ]);
      await tester.pump();
      await _settle(tester);
      final tooltip = switch (status) {
        DownloadStatus.paused => 'Paused · 25%',
        DownloadStatus.failed => 'Download failed',
        _ => 'Downloaded · watch offline',
      };
      expect(find.byTooltip(tooltip), findsNWidgets(2));
    }
    // The selected episode remains downloadable/manageable independently of play.
    final playerDownload = find.descendant(
      of: find.byType(EpisodesPanel),
      matching: find.byTooltip('Downloaded · watch offline'),
    );
    await tester.tap(playerDownload);
    await _settle(tester);
    expect(find.text('Show in folder'), findsOneWidget);
    expect(jumps, 0);
    // Dismiss the menu, then navigate through the episode's title.
    await tester.tapAt(const Offset(5, 5));
    await _settle(tester);
    await tester.tap(
      find.descendant(
        of: find.byType(EpisodesPanel),
        matching: find.text('Episode 1'),
      ),
    );
    await tester.pump();
    expect(
      (container.read(openRoutesProvider).single as TitleRoute).title.id,
      _series.id,
    );
    expect((container.read(openRoutesProvider).single as TitleRoute).season, 1);
    expect(
      (container.read(openRoutesProvider).single as TitleRoute).episodeId,
      _episode(1).id,
    );
    expect(browses, 1);
    expect(jumps, 0);
    await tester.tap(
      find.descendant(
        of: find.byType(EpisodesPanel),
        matching: find.byTooltip('Download'),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Ready to download'), findsOneWidget);
    await tester.pump(const TorrentSettings().autoActionDelay);
    await _settle(tester);
    expect(planner.planned, [_episode(2).id]);
    expect(jumps, 0);
  });

  testWidgets('a season heads its episodes with season-wide controls', (
    tester,
  ) async {
    await _pump(
      tester,
      const DownloadsPage(),
      library: [_entry(_episode(2), 'd2'), _entry(_episode(1), 'd1')],
      downloads: [
        _download('d1', DownloadStatus.downloading),
        _download('d2', DownloadStatus.paused),
      ],
    );
    expect(find.text('${_series.title} · Season 1'), findsOneWidget);
    expect(find.textContaining('0 of 2 downloaded'), findsOneWidget);
    expect(find.byTooltip('Pause season'), findsOneWidget);
    expect(find.byTooltip('Cancel season'), findsOneWidget);
    expect(find.byTooltip('Resume season'), findsNothing);
  });

  testWidgets('cancelling an episode asks, then removes it after cleanup', (
    tester,
  ) async {
    await _pump(
      tester,
      const DownloadsPage(),
      library: [_entry(_episode(1), 'd1'), _entry(_episode(2), 'd2')],
      downloads: [
        _download('d1', DownloadStatus.downloading),
        _download('d2', DownloadStatus.downloading),
      ],
    );
    await tester.tap(find.byTooltip('Cancel download').first);
    await tester.pumpAndSettle();
    expect(find.text('Cancel download?'), findsOneWidget);
    await tester.tap(find.text('Keep downloading'));
    await tester.pumpAndSettle();
    expect(find.text('Episode 1'), findsOneWidget);
    await tester.tap(find.byTooltip('Cancel download').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel download'));
    await tester.pumpAndSettle();
    await _finishCleanup(tester, gone: find.text('Episode 1'));
    expect(find.text('Episode 1'), findsNothing);
    expect(find.text('Episode 2'), findsOneWidget);
  });

  testWidgets('cancelling a season clears its unfinished episodes', (
    tester,
  ) async {
    await _pump(
      tester,
      const DownloadsPage(),
      library: [_entry(_episode(1), 'd1'), _entry(_episode(2), 'd2')],
      downloads: [
        _download('d1', DownloadStatus.downloading),
        _download('d2', DownloadStatus.queued),
      ],
    );
    await tester.tap(find.byTooltip('Cancel season'));
    await tester.pumpAndSettle();
    expect(find.text('Cancel season 1?'), findsOneWidget);
    await tester.tap(find.text('Cancel season'));
    await tester.pumpAndSettle();
    await _finishCleanup(tester, gone: find.textContaining('Episode '));
    expect(find.text('Episode 1'), findsNothing);
    expect(find.text('Episode 2'), findsNothing);
    expect(find.byTooltip('Cancel season'), findsNothing);
  });

  testWidgets('a transfer shows speeds, seeds, peers and time left', (
    tester,
  ) async {
    await _pump(
      tester,
      const DownloadsPage(),
      library: [_entry(_episode(1), 'd1')],
      downloads: [
        _download(
          'd1',
          DownloadStatus.downloading,
        ).copyWith(downloadBytesPerSecond: 1024 * 1024, peers: 7, seeds: 3),
      ],
    );
    expect(find.textContaining('1.0 MB/s'), findsWidgets);
    expect(find.textContaining('3 seeds'), findsWidgets);
    expect(find.textContaining('7 peers'), findsWidgets);
    expect(find.textContaining('50s left'), findsWidgets);
  });

  testWidgets('a paused season offers resume', (tester) async {
    await _pump(
      tester,
      const DownloadsPage(),
      library: [_entry(_episode(2), 'd2'), _entry(_episode(1), 'd1')],
      downloads: [
        _download('d1', DownloadStatus.paused),
        _download('d2', DownloadStatus.paused),
      ],
    );
    expect(find.byTooltip('Resume season'), findsOneWidget);
    expect(find.byTooltip('Pause season'), findsNothing);
  });

  testWidgets('pressing download shows the torrent, then downloads it', (
    tester,
  ) async {
    final planner = await _pump(
      tester,
      Center(
        child: DownloadButton(item: PlaybackItem(title: _movie)),
      ),
    );
    await tester.tap(find.byTooltip('Download'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Ready to download'), findsOneWidget);
    expect(find.byType(TorrentOption), findsOneWidget);
    expect(planner.planned, isEmpty);
    await tester.pump(const TorrentSettings().autoActionDelay);
    await tester.pumpAndSettle();
    expect(find.text('Ready to download'), findsNothing);
    expect(planner.planned, ['tt1']);
    expect(planner.origins.single, LibraryOrigin.manual);
  });

  testWidgets('without a countdown an exact match waits for Download', (
    tester,
  ) async {
    final planner = await _pump(
      tester,
      Center(
        child: DownloadButton(item: PlaybackItem(title: _movie)),
      ),
      countDown: false,
    );
    await tester.tap(find.byTooltip('Download'));
    await tester.pump();
    await tester.pump(const TorrentSettings().autoActionDelay * 2);
    expect(find.text('Ready to download'), findsOneWidget);
    expect(planner.planned, isEmpty);
    await tester.tap(find.text('Download'));
    await tester.pumpAndSettle();
    expect(planner.planned, ['tt1']);
  });

  testWidgets('without review an exact match downloads straight away', (
    tester,
  ) async {
    final planner = await _pump(
      tester,
      Center(
        child: DownloadButton(item: PlaybackItem(title: _movie)),
      ),
      reviewMatches: false,
    );
    await tester.tap(find.byTooltip('Download'));
    await tester.pumpAndSettle();
    expect(find.text('Ready to download'), findsNothing);
    expect(planner.planned, ['tt1']);
  });

  testWidgets('a close match asks even without review', (tester) async {
    final planner = await _pump(
      tester,
      Center(
        child: DownloadButton(item: PlaybackItem(title: _movie)),
      ),
      reviewMatches: false,
      search: FakeSearch(fallback: [fakeRelease(3, resolution: 720)]),
    );
    await tester.tap(find.byTooltip('Download'));
    await _settle(tester);
    expect(find.text('Closest match'), findsOneWidget);
    expect(planner.planned, isEmpty);
    await tester.tap(find.text('Download').last);
    await _settle(tester);
    expect(planner.planned, ['tt1']);
  });

  testWidgets('a season lists its episodes; a miss is skipped to download', (
    tester,
  ) async {
    final planner = await _pump(
      tester,
      Consumer(
        builder: (context, ref, _) => TextButton(
          onPressed: () => ref.read(downloadReviewsProvider.notifier).review([
            _episode(1),
            _episode(2),
          ]),
          child: const Text('Review'),
        ),
      ),
      search: FakeSearch(found: {'tt912': []}),
    );
    await tester.tap(find.text('Review'));
    await _settle(tester);
    expect(find.byType(ReviewRow), findsNWidgets(2));
    expect(find.text('No torrent found'), findsOneWidget);
    expect(find.text('1 needs a look'), findsOneWidget);
    await tester.tap(find.text('Skip 1 not found'));
    await _settle(tester);
    expect(find.text('Skipped'), findsOneWidget);
    await tester.tap(find.text('Download 1'));
    await _settle(tester);
    expect(planner.planned, ['tt911']);
  });

  testWidgets('a download in progress shows its share and a menu', (
    tester,
  ) async {
    final item = _episode(1);
    await _pump(
      tester,
      Center(child: DownloadButton(item: item, labelled: true)),
      library: [_entry(item, 'd1')],
      downloads: [_download('d1', DownloadStatus.downloading, done: 42)],
    );
    expect(find.text('Downloading 42%'), findsOneWidget);
    expect(find.byType(DownloadRing), findsOneWidget);
    await tester.tap(find.text('Downloading 42%'));
    await tester.pumpAndSettle();
    expect(find.text('Pause download'), findsOneWidget);
    expect(find.text('Cancel download'), findsOneWidget);
  });

  testWidgets('a finished download offers play, folder and delete', (
    tester,
  ) async {
    final item = PlaybackItem(title: _movie);
    await _pump(
      tester,
      Center(child: DownloadButton(item: item)),
      library: [_entry(item, 'd1')],
      downloads: [_download('d1', DownloadStatus.completed, done: 100)],
    );
    await tester.tap(find.byTooltip('Downloaded · watch offline'));
    await tester.pumpAndSettle();
    expect(find.text('Play'), findsOneWidget);
    expect(find.text('Show in folder'), findsOneWidget);
    expect(find.text('Delete download'), findsOneWidget);
  });

  testWidgets('with nothing ongoing the page opens on Complete', (
    tester,
  ) async {
    await _pump(
      tester,
      const DownloadsPage(),
      library: [_entry(_episode(1), 'd1')],
      downloads: [_download('d1', DownloadStatus.completed, done: 100)],
    );
    expect(find.text('Episode 1'), findsOneWidget);
    expect(find.text('Open folder'), findsOneWidget);
    await tester.tap(find.text('Ongoing'));
    await tester.pumpAndSettle();
    expect(find.text('Nothing downloading'), findsOneWidget);
  });

  testWidgets('the page lists ongoing, then complete episodes by series', (
    tester,
  ) async {
    await _pump(
      tester,
      const DownloadsPage(),
      library: [
        _entry(_episode(2), 'd2'),
        _entry(_episode(1), 'd1'),
        _entry(PlaybackItem(title: _movie), 'd3'),
        _entry(_episode(3), 'd4'),
      ],
      downloads: [
        _download('d1', DownloadStatus.completed, done: 100),
        _download('d2', DownloadStatus.completed, done: 100),
        _download('d3', DownloadStatus.completed, done: 100),
        _download('d4', DownloadStatus.paused, done: 25),
      ],
      reviews: [
        AutoDownloadReview(_episode(5), 'No exact torrent match to download.'),
      ],
    );
    // Something is ongoing, so the page opens there.
    expect(find.text('Needs your choice'), findsOneWidget);
    expect(find.text('Paused at 25%'), findsOneWidget);
    expect(find.text('Episode 1'), findsNothing);
    await tester.tap(find.text('Complete  3'));
    await tester.pumpAndSettle();
    expect(find.text('Paused at 25%'), findsNothing);
    expect(find.text(_series.title), findsWidgets);
    final first = tester.getTopLeft(find.text('Episode 1')).dy;
    final second = tester.getTopLeft(find.text('Episode 2')).dy;
    expect(first, lessThan(second), reason: 'episodes in order');
  });

  testWidgets('an empty page says how to download', (tester) async {
    await _pump(tester, const DownloadsPage());
    expect(find.text('Nothing downloading'), findsOneWidget);
  });

  for (final width in [1100.0, 700.0, 390.0]) {
    testWidgets('the page fits at $width wide', (tester) async {
      _width = width;
      addTearDown(() => _width = 1280);
      final long = PlaybackItem(
        title: ImdbTitle(
          id: 'tt99',
          title: 'An episode with a long, long name that goes on and on',
        ),
        series: ImdbTitle(id: 'tt98', title: 'A series with a long name too'),
        season: 12,
        episode: 108,
      );
      await _pump(
        tester,
        const DownloadsPage(),
        library: [
          _entry(long, 'd1'),
          _entry(_episode(2), 'd2'),
          _entry(PlaybackItem(title: _movie), 'd3'),
        ],
        downloads: [
          _download('d1', DownloadStatus.downloading, done: 40),
          _download('d2', DownloadStatus.failed),
          _download('d3', DownloadStatus.completed, done: 100),
        ],
        reviews: [
          AutoDownloadReview(long, 'No exact torrent match to download.'),
        ],
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: ProviderScope.containerOf(
            tester.element(find.byType(DownloadsPage)),
          ),
          child: MaterialApp(
            theme: buildSentorrTheme(Brightness.dark),
            home: Scaffold(
              body: Center(
                child: Wrap(
                  children: [
                    DownloadButton(item: long, labelled: true),
                    DownloadButton(item: PlaybackItem(title: _movie)),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('touching the review before its countdown stops it counting', (
    tester,
  ) async {
    final search = FakeSearch()..gate = Completer<void>();
    final planner = await _pump(
      tester,
      Center(
        child: DownloadButton(item: PlaybackItem(title: _movie)),
      ),
      search: search,
    );
    await tester.tap(find.byTooltip('Download'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Finding a torrent'));
    search.gate!.complete();
    await _settle(tester);
    await tester.pump(const TorrentSettings().autoActionDelay);
    await _settle(tester);
    expect(find.text('Ready to download'), findsOneWidget);
    expect(planner.planned, isEmpty);
  });
}
