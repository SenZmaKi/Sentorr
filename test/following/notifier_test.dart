import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/following/models.dart';
import 'package:sentorr/following/notifier.dart';
import 'package:sentorr/following/recovery.dart';
import 'package:sentorr/imdb/models.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/shared/state_clock.dart';
import 'package:sentorr/watching/models.dart';

import '../support/fake_following.dart';
import '../support/fake_history.dart';
import '../support/fake_imdb.dart';

const _hour = Duration(hours: 1);
final _series = fakeTitle(2, series: true);
PlaybackItem _episode(int season, int n) => PlaybackItem(
  title: ImdbTitle(id: 'tt2$season$n', title: 'Episode $n'),
  series: _series,
  season: season,
  episode: n,
);

class _CountingRepository extends MemoryFollowedSeries {
  int writes = 0;
  @override
  Future<void> save(List<FollowedSeries> series) async {
    writes++;
    await super.save(series);
  }
}

void main() {
  late ProviderContainer container;
  late _CountingRepository repository;
  FollowedSeriesNotifier notifier() =>
      container.read(followedSeriesProvider.notifier);
  FollowedSeries only() => container.read(followedSeriesProvider).single;

  setUp(() {
    repository = _CountingRepository();
    container = ProviderContainer(
      overrides: [
        ...followedSeriesOverrides(const [], repository),
        ...watchHistoryOverrides(),
      ],
    );
    addTearDown(container.dispose);
  });

  test('watching an episode follows its series; movies are ignored', () async {
    await notifier().record(
      PlaybackItem(title: fakeTitle(1)),
      position: const Duration(minutes: 20),
      duration: _hour,
    );
    await notifier().record(
      _episode(1, 1),
      position: const Duration(seconds: 5),
      duration: _hour,
    );
    expect(container.read(followedSeriesProvider), isEmpty);
    await notifier().record(
      _episode(1, 1),
      position: const Duration(minutes: 6),
      duration: _hour,
    );
    expect(only().reached, (season: 1, episode: 1));
    expect(only().place!.progress, closeTo(.1, .001));
    expect(repository.saved, hasLength(1));
  });

  test('keeps the furthest episode; finishing keeps it too', () async {
    await notifier().record(_episode(2, 3), position: _hour, duration: _hour);
    expect(only().watchedItem(_episode(2, 3)), true);
    // Rewatching an earlier episode does not move it back.
    await notifier().record(
      _episode(1, 4),
      position: const Duration(minutes: 30),
      duration: _hour,
    );
    expect(only().reached, (season: 2, episode: 3));
    expect(only().place!.number, (season: 1, episode: 4));
    // Watched once, playing it again takes nothing back.
    await notifier().record(
      _episode(2, 3),
      position: const Duration(minutes: 2),
      duration: _hour,
    );
    expect(only().watchedItem(_episode(2, 3)), true);
    expect(only().watchedItem(_episode(2, 2)), false);
    await notifier().record(
      _episode(2, 4),
      position: const Duration(minutes: 1),
      duration: _hour,
    );
    expect(only().reached, (season: 2, episode: 4));
  });

  test('unchanged progress avoids saves and logical revisions', () async {
    await notifier().record(_episode(1, 1), position: _hour, duration: _hour);
    final revision = container.read(stateClockProvider).current;
    final watchedAt = only().watchedAt;
    for (var i = 0; i < 20; i++) {
      await notifier().record(_episode(1, 1), position: _hour, duration: _hour);
    }
    expect(repository.writes, 1);
    expect(container.read(stateClockProvider).current, revision);
    expect(only().watchedAt, watchedAt);
    await notifier().record(_episode(1, 2), position: _hour, duration: _hour);
    expect(repository.writes, 2);
  });

  test('marks notified and unfollows', () async {
    await notifier().record(_episode(1, 1), position: _hour, duration: _hour);
    await notifier().markNotified(_series.id, 'tt9');
    expect(only().notified, 'tt9');
    await notifier().unfollow(_series.id);
    expect(container.read(followedSeriesProvider), isEmpty);
  });

  test('seeds from the furthest episode in the watch history', () {
    WatchEntry entry(int n, Duration position) =>
        WatchEntry.of(_episode(1, n), position: position, duration: _hour);
    final [seeded] = followedFromHistory([
      entry(2, const Duration(minutes: 5)),
      entry(4, const Duration(minutes: 30)),
      WatchEntry.of(
        PlaybackItem(title: fakeTitle(1)),
        position: _hour,
        duration: _hour,
      ),
    ]);
    expect(seeded.reached, (season: 1, episode: 4));
    expect(seeded.place!.progress, .5);
  });

  test('round-trips through JSON', () {
    final s = following(_series, season: 3, episode: 2, notified: 'tt7');
    final back = FollowedSeries.fromJson(s.toJson())!;
    expect(back.reached, s.reached);
    expect(back.notified, 'tt7');
    expect(back.series.id, _series.id);
  });

  test('badly typed fields skip the record or fall back, never throw', () {
    // A cast threw on valid JSON with a wrong type, failing startup.
    // As saved before episodes had marks.
    final good = following(_series, episode: 2).toJson()
      ..remove('watched')
      ..addAll({'season': 1, 'episode': 2, 'progress': 1});
    expect(FollowedSeries.fromJson({...good, 'watchedAt': 123}), isNull);
    final odd = FollowedSeries.fromJson({
      ...good,
      'notified': 5,
      'autoDownload': 'yes',
      'seasonWatches': {
        '1': {'through': 3, 'updatedAt': 7, 'revision': 'x'},
        '2': {
          'through': 3,
          'updatedAt': '2026-01-01T00:00:00Z',
          'revision': 'x',
        },
      },
    })!;
    expect(odd.notified, isNull);
    expect(odd.autoDownload, isNull);
    expect(odd.before!.seasons.keys, [2]);
    expect(odd.before!.seasons[2]!.revision, 0);
  });
}
