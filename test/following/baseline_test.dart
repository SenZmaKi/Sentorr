import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/app/services.dart';
import 'package:sentorr/following/due_episodes.dart';
import 'package:sentorr/following/marking.dart';
import 'package:sentorr/following/models.dart';
import 'package:sentorr/following/notifier.dart';
import 'package:sentorr/following/snapshot.dart';
import 'package:sentorr/imdb/models.dart';
import 'package:sentorr/lists/mark_watched.dart';
import 'package:sentorr/lists/series_standing.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/shared/state_clock.dart';
import 'package:sentorr/sync/payload.dart';
import 'package:sentorr/sync/user_state.dart';
import 'package:sentorr/titles/pick_up.dart';
import 'package:sentorr/watching/models.dart';
import 'package:sentorr/watching/notifier.dart';

import '../support/fake_following.dart';
import '../support/fake_history.dart';
import '../support/fake_imdb.dart';
import '../support/fake_lists.dart';

final _show = fakeTitle(2, series: true);
const _hour = Duration(hours: 1);

ImdbEpisode _aired(int season, int n) => ImdbEpisode(
  title: ImdbTitle(id: 'tt9$season$n', title: 'Episode $n'),
  seasonNumber: season,
  episodeNumber: n,
  releaseDate: const ImdbDate(year: 2024, month: 1, day: 1),
);

final _imdb = FakeImdbRepository(
  trending: [_show],
  seasons: {
    _show.id: [1, 2],
  },
  episodes: {
    '${_show.id}/1': [_aired(1, 1), _aired(1, 2)],
    '${_show.id}/2': [_aired(2, 1), _aired(2, 2)],
  },
);

PlaybackItem _item(int season, int n) => PlaybackItem(
  title: _aired(season, n).title,
  series: _show,
  season: season,
  episode: n,
);

ProviderContainer _device({
  List<FollowedSeries> followed = const [],
  List<WatchEntry> history = const [],
}) {
  final c = ProviderContainer(
    overrides: [
      stateClockProvider.overrideWithValue(StateClock()),
      imdbRepositoryProvider.overrideWithValue(_imdb),
      ...watchHistoryOverrides(history, MemoryWatchHistory()),
      ...followedSeriesOverrides(followed, MemoryFollowedSeries()),
      ...watchListsOverrides(const [], MemoryWatchLists()),
    ],
  );
  addTearDown(c.dispose);
  return c;
}

Future<void> _play(ProviderContainer c, PlaybackItem item, double part) async {
  await c
      .read(watchHistoryProvider.notifier)
      .record(item, position: _hour * part, duration: _hour);
  await c
      .read(followedSeriesProvider.notifier)
      .record(item, position: _hour * part, duration: _hour);
}

FollowedSeries _of(ProviderContainer c) => c.read(followedProvider(_show.id))!;

void main() {
  const first = (season: 1, episode: 1), last = (season: 2, episode: 2);

  test('watching from the start counts after only following', () async {
    final c = _device();
    await c.read(followedSeriesProvider.notifier).follow(_show);
    expect(await standingOf(_imdb, _of(c)), isNull);
    expect(await pickUpFor(_imdb, followed: _of(c)), isNull);
    // A sample does not start it.
    await _play(c, _item(1, 1), .001);
    expect(_of(c).manual, isTrue);

    await _play(c, _item(1, 1), 1);
    expect(c.read(episodeSeenProvider((_show.id, refOf(_item(1, 1))))), isTrue);
    expect(
      c.read(episodeSeenProvider((_show.id, refOf(_item(2, 2))))),
      isFalse,
    );
    expect(
      await standingOf(_imdb, _of(c)),
      isA<UpNext>().having((s) => s.next.episode, 'next', 2),
    );
    final pick = await pickUpFor(_imdb, followed: _of(c));
    expect(pick!.item!.id, 'tt912');
    // New episodes still count from where the series was followed.
    expect(_of(c).newAfter, last);
    expect(await dueEpisodes(_imdb, _of(c), after: _of(c).newAfter), isEmpty);
  });

  test('progress survives syncing with a device that only follows', () async {
    for (final watcherFirst in [true, false]) {
      final follower = _device(), watcher = _device();
      await follower.read(followedSeriesProvider.notifier).follow(_show);
      await _play(watcher, _item(1, 1), 1);
      final states = [
        for (final c in [watcher, follower]) c.read(userStateSyncProvider),
      ];
      final order = watcherFirst ? states : states.reversed.toList();
      await order[0].merge(order[1].current());
      await order[1].merge(order[0].current());
      await order[0].merge(order[1].current());
      for (final c in [watcher, follower]) {
        expect(_of(c).reached, first, reason: '$watcherFirst');
        expect(_of(c).place!.progress, 1);
        expect(_of(c).newAfter, last);
      }
      expect(
        states[0].current().following.matches(states[1].current().following),
        isTrue,
      );
    }
  });

  test('records round-trip, followed or watched', () {
    final followed = followedOnly(_show, season: 2, episode: 2);
    final watched = played(
      followed,
      _item(1, 1),
      _hour * .5,
      .5,
      DateTime.now(),
      () => 4,
    )!;
    for (final s in [followed, watched]) {
      final snapshot = FollowedSnapshot([s], const {});
      final back = FollowedSnapshot.fromJson(
        jsonDecode(jsonEncode(snapshot.toJson())),
      );
      expect(back.matches(snapshot), isTrue);
      expect(back.series.single.reached, s.reached);
      expect(back.series.single.baseline, s.baseline);
    }
  });

  test('forgotten progress stays forgotten on both devices', () async {
    final a = _device(), b = _device();
    await _play(a, _item(2, 1), 1);
    await a.read(followedSeriesProvider.notifier).setNotify(_show.id, false);
    final states = [
      for (final c in [a, b]) c.read(userStateSyncProvider),
    ];
    await states[1].merge(states[0].current());
    await a.read(watchHistoryProvider.notifier).remove(_show.id);
    await a.read(followedSeriesProvider.notifier).forgetProgress(_show.id);
    final SyncPayload stale = states[1].current();
    await states[1].merge(states[0].current());
    await states[0].merge(stale);
    for (final c in [a, b]) {
      expect(_of(c).manual, isTrue);
      expect(_of(c).notify, isFalse);
      expect(_of(c).newAfter, (season: 2, episode: 1));
      expect(c.read(watchHistoryProvider), isEmpty);
    }
  });
}
