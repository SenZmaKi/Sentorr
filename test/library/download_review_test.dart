import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/app/services.dart';
import 'package:sentorr/downloads/manager.dart';
import 'package:sentorr/downloads/models.dart';
import 'package:sentorr/downloads/queue.dart';
import 'package:sentorr/downloads/repository.dart';
import 'package:sentorr/imdb/models.dart';
import 'package:sentorr/library/download_review.dart';
import 'package:sentorr/library/models.dart';
import 'package:sentorr/library/notifier.dart';
import 'package:sentorr/library/pending_downloads.dart';
import 'package:sentorr/library/planner.dart';
import 'package:sentorr/library/season_download.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/player/torrent_search.dart';
import 'package:sentorr/settings/models.dart';
import 'package:sentorr/shared/persistence/json_file_store.dart';
import 'package:sentorr/torrents/match.dart';
import 'package:sentorr/torrents/resolution_models.dart';

import '../support/fake_download_torrents.dart';
import '../support/fake_imdb.dart';
import '../support/fake_library.dart';
import '../support/fake_planner.dart';
import '../support/fake_search.dart';
import '../support/fake_torrents.dart';

final _series = fakeTitle(2, series: true);
final _past = DateTime.now().subtract(const Duration(days: 30));
final _future = DateTime.now().add(const Duration(days: 30));

ImdbEpisode _episode(int n, DateTime aired) => ImdbEpisode(
  title: ImdbTitle(id: 'tt91$n', title: 'Episode $n'),
  seasonNumber: 1,
  episodeNumber: n,
  releaseDate: ImdbDate(year: aired.year, month: aired.month, day: aired.day),
);

PlaybackItem _item(int n) => PlaybackItem(
  title: ImdbTitle(id: 'tt91$n', title: 'Episode $n'),
  series: _series,
  season: 1,
  episode: n,
);

class _MemoryQueue extends DownloadRepository {
  _MemoryQueue() : super(JsonFileStore(File('unused')));

  @override
  Future<void> save(List<DownloadItem> items) async {}
}

void main() {
  late FakePlanner planner;
  late FakeSearch search;
  setUp(() {
    planner = FakePlanner();
    search = FakeSearch();
  });

  ProviderContainer container({
    List<LibraryEntry> library = const [],
    bool review = false,
  }) {
    final c = ProviderContainer(
      overrides: [
        initialSettingsProvider.overrideWithValue(
          AppSettings(downloads: DownloadPreferences(reviewMatches: review)),
        ),
        imdbRepositoryProvider.overrideWithValue(
          FakeImdbRepository(
            episodes: {
              'tt2/1': [
                _episode(1, _past),
                _episode(2, _past),
                _episode(3, _past),
                _episode(4, _future),
              ],
            },
          ),
        ),
        ...libraryOverrides(library),
        downloadPlannerProvider.overrideWithValue(planner),
        torrentSearchProvider.overrideWithValue(search.call),
        downloadQueueProvider.overrideWithValue(
          DownloadQueue(FakeTorrents(), _MemoryQueue()),
        ),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  DownloadReview only(ProviderContainer c) =>
      c.read(downloadReviewsProvider).single;

  /// Lets the review list and search until it settles.
  Future<void> settle() async {
    for (var i = 0; i < 20; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  test(
    'review consumes speculative discovery without searching again',
    () async {
      final c = container();
      final item = _item(1);
      final prefetched = search.call(item);
      await c.read(downloadReviewsProvider.notifier).review([
        item,
      ], resolution: prefetched);
      expect(search.searched, [item.id]);
      expect(planner.planned, [item.id]);
    },
  );

  test(
    'an exact season queues aired episodes not yet downloaded, in order',
    () async {
      final file = File(
        '${(await Directory.systemTemp.createTemp('review')).path}/2.mkv',
      )..createSync();
      final c = container(
        library: [
          LibraryEntry(
            item: _item(2),
            downloadId: 'd2',
            release: fakeRelease(2),
            fileIndex: 0,
            path: file.path,
            addedAt: DateTime(2026),
          ),
        ],
      );
      final queued = await c
          .read(downloadReviewsProvider.notifier)
          .reviewSeason(_series, 1);
      expect([for (final i in queued) i.id], ['tt911', 'tt913']);
      expect(planner.planned, ['tt911', 'tt913']);
      expect(planner.given.every((t) => t != null), isTrue);
      expect(c.read(downloadReviewsProvider), isEmpty);
      expect(c.read(planningProvider), isEmpty);
    },
  );

  test('a season pack found once serves the rest of the season', () async {
    search.fallback = [fakeRelease(9, pack: true)];
    await container()
        .read(downloadReviewsProvider.notifier)
        .reviewSeason(_series, 1);
    expect(search.searched, ['tt911']);
    expect(planner.given.map((t) => t!.release.infoHash).toSet(), {
      fakeRelease(9).infoHash,
    });
    expect(planner.planned, ['tt911', 'tt912', 'tt913']);
  });

  test('reviewing downloads waits for the viewer before queueing', () async {
    final c = container(review: true);
    final reviews = c.read(downloadReviewsProvider.notifier);
    final done = reviews.review([_item(1)]);
    await settle();
    final r = only(c);
    expect(r.shown, isTrue);
    expect(r.exact, isTrue);
    expect(planner.planned, isEmpty);
    expect(c.read(planningProvider), {'tt911'});
    await reviews.confirm(r.id);
    expect((await done).single.id, 'tt911');
    expect(planner.planned, ['tt911']);
  });

  test('a close match is shown even when downloads are not reviewed', () async {
    search.fallback = [fakeRelease(3, resolution: 720)];
    final c = container();
    final reviews = c.read(downloadReviewsProvider.notifier);
    unawaited(reviews.review([_item(1)]));
    await settle();
    final r = only(c);
    expect(r.shown, isTrue);
    expect(r.entries.single.status, ReviewStatus.close);
    expect(planner.planned, isEmpty);
  });

  test('a miss blocks the review until it is skipped', () async {
    search.found = {'tt912': []};
    final c = container();
    final reviews = c.read(downloadReviewsProvider.notifier);
    final done = reviews.reviewSeason(_series, 1);
    await settle();
    var r = only(c);
    expect(r.blocked, isTrue);
    expect(r.entry('tt912')!.status, ReviewStatus.missing);
    await reviews.confirm(r.id);
    expect(planner.planned, isEmpty, reason: 'blocked reviews wait');
    reviews.skipMissing(r.id);
    r = only(c);
    expect(r.blocked, isFalse);
    await reviews.confirm(r.id);
    expect([for (final i in await done) i.id], ['tt911', 'tt913']);
  });

  test('choosing a torrent replaces the one found', () async {
    final c = container(review: true);
    final reviews = c.read(downloadReviewsProvider.notifier);
    unawaited(reviews.review([_item(1)]));
    await settle();
    final other = fakeCandidate(fakeRelease(5));
    reviews.choose(only(c).id, 'tt911', other);
    expect(only(c).entries.single.status, ReviewStatus.chosen);
    await reviews.confirm(only(c).id);
    expect(planner.given.single, same(other));
  });

  test('cancel stops the search and queues nothing', () async {
    search.gate = Completer<void>();
    final c = container();
    final reviews = c.read(downloadReviewsProvider.notifier);
    final done = reviews.reviewSeason(_series, 1);
    await settle();
    reviews.cancelSeason(_series.id, 1);
    expect(await done, isEmpty);
    search.gate!.complete();
    await settle();
    expect(planner.planned, isEmpty);
    expect(c.read(downloadReviewsProvider), isEmpty);
    expect(c.read(planningProvider), isEmpty);
  });

  test('cancelling movies stops those not queued yet', () async {
    planner.gate = Completer<void>();
    final c = container();
    final reviews = c.read(downloadReviewsProvider.notifier);
    final movies = [
      for (final n in [31, 32]) PlaybackItem(title: fakeTitle(n)),
    ];
    final done = reviews.review(movies);
    await settle();
    expect(c.read(downloadReviewsProvider), isEmpty, reason: 'confirmed');
    // Another request's downloads are none of its business.
    reviews.cancelItems({'tt31'});
    reviews.cancelItems({'tt31', 'tt32'});
    planner.gate!.complete();
    expect(await done, isEmpty);
    await settle();
    expect(planner.planned, isEmpty);
  });

  test('a pack lacking an episode is not searched again', () async {
    final pack = fakeCandidate(fakeRelease(9, pack: true));
    planner.missing = {'tt912'};
    final c = container();
    await expectLater(
      c.read(seasonDownloadsProvider.notifier).queue(_series, 1, [
        for (final n in [1, 2, 3]) (item: _item(n), torrent: pack),
      ]),
      throwsA(
        isA<SeasonDownloadException>().having(
          (e) => e.failed.keys.single.id,
          'failed',
          'tt912',
        ),
      ),
    );
    expect(planner.planned, ['tt911', 'tt913']);
    // The planner falls back to a search itself; a second one would repeat it.
    expect(planner.given, [pack, pack, pack]);
  });

  test(
    'a budget refusal is not taken for a pack lacking the episode',
    () async {
      final pack = fakeCandidate(fakeRelease(9, pack: true));
      planner.overBudget = {'tt912'};
      final c = container();
      await expectLater(
        c.read(seasonDownloadsProvider.notifier).queue(_series, 1, [
          for (final n in [1, 2]) (item: _item(n), torrent: pack),
        ]),
        throwsA(isA<SeasonDownloadException>()),
      );
      expect(planner.given, [pack, pack], reason: 'no search after a refusal');
    },
  );

  test('picks confirmed while the season is queueing join it', () async {
    final pack = fakeCandidate(fakeRelease(9, pack: true));
    planner.gate = Completer<void>();
    final seasons = container().read(seasonDownloadsProvider.notifier);
    final first = seasons.queue(_series, 1, [(item: _item(1), torrent: pack)]);
    await settle();
    final second = seasons.queue(_series, 1, [(item: _item(2), torrent: pack)]);
    planner.gate!.complete();
    expect([for (final i in await first) i.id], ['tt911']);
    expect([for (final i in await second) i.id], ['tt912']);
    expect(planner.planned, ['tt911', 'tt912']);
  });

  test('episodes without dates count once a later one aired', () async {
    ImdbEpisode undated(int n) => ImdbEpisode(
      title: ImdbTitle(id: 'tt91$n', title: 'Episode $n'),
      seasonNumber: 1,
      episodeNumber: n,
    );
    final imdb = FakeImdbRepository(
      episodes: {
        'tt2/1': [
          _episode(1, _past),
          undated(2),
          _episode(3, _past),
          undated(4),
          _episode(5, _future),
        ],
      },
    );
    final aired = await airedEpisodes(imdb, _series, 1);
    expect([for (final i in aired) i.id], ['tt911', 'tt912', 'tt913']);
  });

  test(
    'an episode downloads by itself after its season is cancelled',
    () async {
      final c = container();
      final queue = c.read(downloadQueueProvider);
      await queue.cancelBatch('${_series.id}:season:1');
      expect(queue.batchCancelled('${_series.id}:season:1'), isTrue);
      await c.read(downloadReviewsProvider.notifier).review([_item(1)]);
      expect(planner.planned, ['tt911']);
      expect(queue.batchCancelled('${_series.id}:season:1'), isFalse);
    },
  );

  test('a confirmed download is listed until queued, and cancels', () async {
    final c = container();
    planner.gate = Completer<void>();
    final done = c.read(downloadReviewsProvider.notifier).review([_item(1)]);
    expect(
      c.read(pendingDownloadsProvider)['tt911']!.stage,
      PendingStage.finding,
    );
    await settle();
    final pending = c.read(pendingDownloadsProvider)['tt911']!;
    expect(pending.stage, PendingStage.preparing);
    pending.cancel();
    expect(c.read(pendingDownloadsProvider), isEmpty);
    expect(await done, isEmpty);
    planner.gate!.complete();
    await settle();
    expect(planner.planned, isEmpty);
  });

  test("a season pack's compromise shows on every episode sharing it", () {
    final pack = TorrentCandidate(
      release: fakeRelease(1, pack: true),
      score: 0,
      qualityScore: 0,
      availabilityScore: 0,
      sizeScore: 0,
      requiresFileSelection: true,
    );
    final other = TorrentCandidate(
      release: fakeRelease(2, pack: true),
      score: 0,
      qualityScore: 0,
      availabilityScore: 0,
      sizeScore: 0,
      requiresFileSelection: true,
    );
    final preferences = TorrentPreferences(preferredResolution: 720);
    final match = TorrentMatch.forCandidate(pack, preferences);
    expect(match.exact, isFalse);
    final shared = ReviewEntry(_item(2)).sharing(pack, match);
    expect(shared.status, ReviewStatus.close);
    expect(shared.shares(pack), isTrue);
    // Chosen by the viewer, it needs no second look.
    expect(
      ReviewEntry(_item(2)).sharing(other, null).status,
      ReviewStatus.ready,
    );
  });

  test('searching under its own title again clears the custom one', () {
    final e = ReviewEntry(_item(1)).startSearch(title: 'Other');
    expect(e.title, 'Other');
    expect(e.startSearch().title, isNull);
  });

  test('cancelling one movie asked for with others leaves them', () async {
    search.gate = Completer<void>();
    final c = container();
    final movies = [
      for (final n in [31, 32]) PlaybackItem(title: fakeTitle(n)),
    ];
    final done = c.read(downloadReviewsProvider.notifier).review(movies);
    await settle();
    c.read(pendingDownloadsProvider)['tt31']!.cancel();
    expect(c.read(planningProvider), {'tt32'});
    search.gate!.complete();
    expect([for (final i in await done) i.id], ['tt32']);
    expect(planner.planned, ['tt32']);
    expect(c.read(pendingDownloadsProvider), isEmpty);
  });
}
