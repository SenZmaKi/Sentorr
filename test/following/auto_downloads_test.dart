import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/app/services.dart';
import 'package:sentorr/downloads/background_hold.dart';
import 'package:sentorr/downloads/manager.dart';
import 'package:sentorr/downloads/models.dart';
import 'package:sentorr/downloads/queue.dart';
import 'package:sentorr/downloads/repository.dart';
import 'package:sentorr/following/auto_downloads.dart';
import 'package:sentorr/following/due_episodes.dart';
import 'package:sentorr/imdb/models.dart';
import 'package:sentorr/library/budget.dart';
import 'package:sentorr/lists/notifier.dart';
import 'package:sentorr/library/models.dart';
import 'package:sentorr/library/notifier.dart';
import 'package:sentorr/library/planner.dart';
import 'package:sentorr/notifications/notification_service.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/settings/models.dart';
import 'package:sentorr/settings/notifier.dart';
import 'package:sentorr/shared/persistence/json_file_store.dart';
import 'package:sentorr/torrents/resolution_models.dart';

import '../support/fake_download_torrents.dart';
import '../support/fake_following.dart';
import '../support/fake_lists.dart';
import '../support/fake_imdb.dart';
import '../support/fake_library.dart';
import '../support/fake_planner.dart';
import '../support/fake_torrents.dart';

final _series = fakeTitle(2, series: true);
final _past = DateTime.now().subtract(const Duration(days: 30));
final _future = DateTime.now().add(const Duration(days: 30));

ImdbEpisode _episode(int season, int n, DateTime aired) => ImdbEpisode(
  title: ImdbTitle(id: 'tt9$season$n', title: 'Episode $n'),
  seasonNumber: season,
  episodeNumber: n,
  releaseDate: ImdbDate(year: aired.year, month: aired.month, day: aired.day),
);

final _imdb = FakeImdbRepository(
  trending: [_series],
  seasons: {
    'tt2': [1, 2],
  },
  episodes: {
    'tt2/1': [
      _episode(1, 1, _past),
      _episode(1, 2, _past),
      _episode(1, 3, _past),
    ],
    'tt2/2': [_episode(2, 1, _past), _episode(2, 2, _future)],
  },
);

/// Hands out the same next-page cursor forever.
class _LoopingImdb extends FakeImdbRepository {
  _LoopingImdb() : super(trending: [_series], seasons: _imdb.seasons);

  @override
  Future<ImdbPage<ImdbEpisode>> getEpisodes(
    String id,
    int seasonNumber, {
    int limit = 20,
    String? cursor,
    bool refresh = false,
    CancelToken? cancelToken,
  }) async => ImdbPage(items: const [], nextCursor: 'again');
}

/// Refuses every download while [full].
class _BudgetPlanner extends FakePlanner {
  bool full = true;

  @override
  Future<TorrentCandidate?> download(
    PlaybackItem item, {
    TorrentCandidate? torrent,
    LibraryOrigin origin = LibraryOrigin.manual,
    String? reason,
    CancelToken? cancel,
  }) async {
    if (full) throw const DownloadBudgetFull();
    return super.download(item, origin: origin, reason: reason, cancel: cancel);
  }
}

class _Notifications extends NotificationService {
  final shown = <String>[];

  @override
  Future<bool> showNewEpisode({
    required SeriesTarget target,
    required String title,
    required String body,
  }) async {
    shown.add(body);
    return true;
  }
}

class _Hold extends Notifier<BackgroundHold?> {
  @override
  BackgroundHold? build() => null;

  void set(BackgroundHold? hold) => state = hold;
}

final _holdProvider = NotifierProvider<_Hold, BackgroundHold?>(_Hold.new);

LibraryEntry _entry(int episode) => LibraryEntry(
  item: PlaybackItem(
    title: ImdbTitle(id: 'tt91$episode', title: 'Episode $episode'),
    series: _series,
    season: 1,
    episode: episode,
  ),
  downloadId: 'gone-$episode',
  release: fakeRelease(episode),
  fileIndex: 0,
  path: '/nowhere/$episode.mkv',
  addedAt: DateTime(2026),
  origin: LibraryOrigin.series,
);

void main() {
  late Directory root;
  late FakePlanner planner;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('sentorr-auto-');
    planner = FakePlanner();
  });
  tearDown(() => root.delete(recursive: true));

  ProviderContainer container({
    AutoDownload mode = AutoDownload.chosen,
    bool? own = true,
    int keep = 0,
    int reached = 1,
    double progress = .3,
    List<LibraryEntry> library = const [],
    List<Override> extra = const [],
  }) {
    final c = ProviderContainer(
      overrides: [
        imdbRepositoryProvider.overrideWithValue(_imdb),
        initialSettingsProvider.overrideWithValue(
          AppSettings(
            following: FollowingSettings(
              autoDownload: mode,
              keepEpisodes: keep,
            ),
          ),
        ),
        ...watchingOverrides([_series]),
        ...followedSeriesOverrides([
          following(
            _series,
            episode: reached,
            progress: progress,
          ).copyWith(autoDownload: own, resetAutoDownload: own == null),
        ]),
        ...libraryOverrides(library),
        downloadPlannerProvider.overrideWithValue(planner),
        backgroundHoldProvider.overrideWith((ref) => ref.watch(_holdProvider)),
        downloadQueueProvider.overrideWithValue(
          DownloadQueue(
            FakeTorrents(),
            DownloadRepository(JsonFileStore(File('${root.path}/q.json'))),
          ),
        ),
        downloadsDirectoryProvider.overrideWithValue(root.path),
        ...extra,
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  test(
    'the episode left partway is due, then the aired ones after it',
    () async {
      final due = await dueEpisodes(
        _imdb,
        following(_series, episode: 1, progress: .3),
      );
      expect(
        [for (final i in due) (i.season, i.episode)],
        [(1, 1), (1, 2), (1, 3), (2, 1)],
      );
      expect(due.first.series!.id, 'tt2');
    },
  );

  test('skipped episodes do not count toward the limit', () async {
    // A backlog of downloaded or reviewed episodes hid every later one.
    final due = await dueEpisodes(
      _imdb,
      following(_series, episode: 1, progress: .3),
      limit: 2,
      skip: (item) => item.id == 'tt912',
    );
    expect([for (final i in due) (i.season, i.episode)], [(1, 1), (1, 3)]);
  });

  test('a repeated episode page cursor fails instead of looping', () {
    expect(
      dueEpisodes(_LoopingImdb(), following(_series, episode: 1)),
      throwsFormatException,
    );
  });

  test('a series with auto-download on queues what is due', () async {
    final c = container();
    planner.missing = {'tt913'};
    await c.read(autoDownloadsProvider).check('tt2');
    expect(planner.planned, ['tt912', 'tt921']);
    expect(planner.origins, everyElement(LibraryOrigin.series));
    final reviews = c.read(autoDownloadReviewsProvider);
    expect(reviews.single.item.id, 'tt913');
    // A review is not retried until it is dismissed or handled.
    await c.read(autoDownloadsProvider).check('tt2');
    expect(planner.planned, ['tt912', 'tt921', 'tt912', 'tt921']);
    c.read(autoDownloadReviewsProvider.notifier).dismiss('tt913');
    expect(c.read(autoDownloadReviewsProvider), isEmpty);
  });

  test('switches and the settings default decide who downloads', () async {
    await container(own: null).read(autoDownloadsProvider).checkAll();
    expect(planner.planned, isEmpty, reason: 'chosen needs the switch on');
    await container(
      mode: AutoDownload.all,
      own: null,
    ).read(autoDownloadsProvider).checkAll();
    expect(planner.planned, hasLength(3));
    planner.planned.clear();
    await container(mode: AutoDownload.off)
        .read(autoDownloadsProvider)
        .checkAll();
    expect(planner.planned, isEmpty, reason: 'off overrides the switch');
  });

  test('watched episodes past the limit are deleted', () async {
    final c = container(
      keep: 2,
      reached: 3,
      progress: 1,
      library: [for (var n = 1; n <= 4; n++) _entry(n)],
    );
    expect(c.read(autoDownloadsProvider).deletedBy(2), 2);
    expect(c.read(autoDownloadsProvider).deletedBy(4), 0);
    expect(c.read(libraryProvider), hasLength(4));
    await c.read(autoDownloadsProvider).check('tt2');
    expect([for (final e in c.read(libraryProvider)) e.item.episode]..sort(), [
      3,
      4,
    ]);
  });

  test('fewer episodes than the limit are all kept', () async {
    // Taking a negative count of watched episodes threw, ending the check
    // and every series after it.
    final c = container(
      keep: 5,
      reached: 3,
      progress: 1,
      library: [_entry(1), _entry(2)],
    );
    await c.read(autoDownloadsProvider).check('tt2');
    expect([for (final e in c.read(libraryProvider)) e.item.episode]..sort(), [
      1,
      2,
    ]);
  });

  test('unwatched episodes stay past the limit', () async {
    // Trimming the next episodes to watch had them due again on each check,
    // downloading and deleting them over and over.
    final c = container(keep: 1, library: [_entry(2), _entry(3)]);
    await c.read(autoDownloadsProvider).check('tt2');
    await c.read(autoDownloadsProvider).check('tt2');
    expect([for (final e in c.read(libraryProvider)) e.item.episode]..sort(), [
      2,
      3,
    ]);
    expect(planner.planned, ['tt921', 'tt921']);
  });

  test('an episode with no room is tried again once there is', () async {
    // The review kept it out of every later check, despite saying the
    // next check would try again.
    final full = _BudgetPlanner();
    planner = full;
    final c = container();
    await c.read(autoDownloadsProvider).check('tt2');
    expect(c.read(autoDownloadReviewsProvider).single.item.id, 'tt912');
    full.full = false;
    await c.read(autoDownloadsProvider).check('tt2');
    expect(full.planned, ['tt912', 'tt913', 'tt921']);
    expect(c.read(autoDownloadReviewsProvider), isEmpty);
  });

  test('a hold mid-check stops it, and it runs again once lifted', () async {
    final c = container();
    final gate = planner.gate = Completer<void>();
    final checking = c.read(autoDownloadsProvider).check('tt2');
    c.read(autoDownloadsProvider).start();
    await Future<void>.delayed(Duration.zero);
    c.read(_holdProvider.notifier).set(BackgroundHold.mobileData);
    await Future<void>.delayed(Duration.zero);
    gate.complete();
    await checking;
    expect(planner.planned, isEmpty);
    planner.gate = null;
    c.read(_holdProvider.notifier).set(null);
    await Future<void>.delayed(Duration.zero);
    // Queued behind the run the lift started, so both are done after it.
    await c.read(autoDownloadsProvider).checkAll();
    expect(planner.planned, hasLength(6), reason: 'the lift ran a check');
  });

  test('turning the default on checks at once', () async {
    final c = container(own: null);
    c.read(autoDownloadsProvider).start();
    c.read(settingsProvider.notifier).state = const AppSettings(
      following: FollowingSettings(autoDownload: AutoDownload.all),
    );
    await pumpEventQueue();
    expect(planner.planned, ['tt912', 'tt913', 'tt921']);
  });

  for (final removed in [false, true]) {
    test(
      'an episode is announced once on disk, though still shared, '
      '${removed ? 'but not once its series is off the lists' : ''}',
      () async {
        final notifications = _Notifications();
        final changes = StreamController<List<DownloadItem>>();
        addTearDown(changes.close);
        DownloadItem at(DownloadStatus status, {DateTime? sharedFrom}) =>
            DownloadItem(
              id: 'gone-2',
              job: TorrentDownloadJob(
                title: 'Episode 2',
                magnet: Uri.parse('magnet:?xt=urn:btih:2'),
                destinationDirectory: root.path,
              ),
              status: status,
              seedingStartedAt: sharedFrom,
            );
        final c = container(
          library: [_entry(2).owned(LibraryOrigin.series)],
          extra: [
            notificationServiceProvider.overrideWithValue(notifications),
            downloadsProvider.overrideWith((ref) => changes.stream),
          ],
        );
        c.read(autoDownloadsProvider).start();
        changes.add([at(DownloadStatus.downloading)]);
        await Future<void>.delayed(Duration.zero);
        expect(notifications.shown, isEmpty);
        if (removed) {
          await c.read(watchListsProvider.notifier).set(_series, null);
        }
        for (final status in [
          DownloadStatus.seeding,
          DownloadStatus.completed,
        ]) {
          changes.add([at(status, sharedFrom: DateTime(2026))]);
          await Future<void>.delayed(Duration.zero);
        }
        expect(notifications.shown, hasLength(removed ? 0 : 1));
      },
    );
  }
}
