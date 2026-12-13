import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/backup/watch_backup.dart';
import 'package:sentorr/following/snapshot.dart';
import 'package:sentorr/shared/persistence/json_file_store.dart';
import 'package:sentorr/sync/payload.dart';
import 'package:sentorr/tmdb/client.dart';
import 'package:sentorr/tmdb/ids.dart';

import '../support/fake_paths.dart';
import '../support/json_adapter.dart';

void main() {
  late File file;
  late JsonAdapter tmdb;
  var reply = (200, <String, Object?>{});

  setUp(() async {
    file = (await temporaryAppPaths()).tmdbIdsFile;
    reply = (200, {});
    tmdb = JsonAdapter((_) => reply);
  });

  TmdbIds ids({void Function()? onChanged}) {
    final store = JsonFileStore(file);
    addTearDown(() => store.flushed);
    return TmdbIds(
      () => store,
      () => TmdbClient(tmdb.dio, token: 'token'),
      onChanged: onChanged,
    );
  }

  test('a found series is asked for once and kept for good', () async {
    reply = (
      200,
      {
        'movie_results': [],
        'tv_results': [
          {'id': 1396},
        ],
      },
    );
    final first = ids();
    expect(await first.find('tt0903747'), (
      tv: true,
      id: 1396,
      season: null,
      episode: null,
    ));
    expect(await first.find('tt0903747'), (
      tv: true,
      id: 1396,
      season: null,
      episode: null,
    ));
    expect(tmdb.requests.single.uri.path, '/3/find/tt0903747');
    expect(tmdb.requests.single.headers['Authorization'], 'Bearer token');

    // Another launch reads it back without asking.
    expect(await ids().find('tt0903747'), (
      tv: true,
      id: 1396,
      season: null,
      episode: null,
    ));
    expect(tmdb.requests, hasLength(1));
  });

  test('an episode keeps TMDB\'s own numbering', () async {
    reply = (
      200,
      {
        'tv_episode_results': [
          {'id': 3, 'show_id': 85937, 'season_number': 4, 'episode_number': 5},
        ],
      },
    );
    const placed = (tv: true, id: 85937, season: 4, episode: 5);
    expect(await ids().find('tt27643967'), placed);
    // Read back from disk by another launch.
    expect(await ids().find('tt27643967'), placed);
    expect(tmdb.requests, hasLength(1));
  });

  test('misses are remembered per launch and outages not at all', () async {
    final first = ids();
    expect(await first.find('tt1'), isNull);
    expect(await first.find('tt1'), isNull);
    expect(tmdb.requests, hasLength(1));

    reply = (503, {});
    expect(await first.find('tt2'), isNull);
    reply = (
      200,
      {
        'movie_results': [
          {'id': 27205},
        ],
      },
    );
    expect(await first.find('tt2'), (
      tv: false,
      id: 27205,
      season: null,
      episode: null,
    ));

    // A miss is asked again next launch, in case TMDB has added it.
    reply = (200, {});
    expect(await ids().find('tt1'), isNull);
    expect(tmdb.requests, hasLength(4));
  });

  test('devices merge by union through the sync payload', () async {
    var changes = 0;
    final local = ids(onChanged: () => changes++);
    await local.merge(
      const TmdbIdsSnapshot({
        'tt0903747': (tv: true, id: 1396, season: null, episode: null),
      }),
    );
    final payload = SyncPayload.fromJson(
      SyncPayload(
        watch: const WatchSnapshot([], {}),
        following: const FollowedSnapshot([], {}),
        tmdbIds: const TmdbIdsSnapshot({
          'tt0903747': (tv: true, id: 9, season: null, episode: null),
          'tt1375666': (tv: false, id: 27205, season: null, episode: null),
        }),
      ).toJson()..['tmdbIds']['ids']['junk'] = 'tv/1',
    );
    await local.merge(payload.tmdbIds);
    expect(local.snapshot.ids, {
      'tt0903747': (tv: true, id: 1396, season: null, episode: null),
      'tt1375666': (tv: false, id: 27205, season: null, episode: null),
    });
    expect(changes, 2);

    // Nothing new: no write and no sync.
    await local.merge(payload.tmdbIds);
    expect(changes, 2);
  });

  test('a payload from before TMDB ids were shared reads as none', () {
    expect(TmdbIdsSnapshot.fromJson(null).ids, isEmpty);
  });

  test('cancelling a lookup is not mistaken for a miss', () async {
    final cancel = CancelToken()..cancel();
    await expectLater(
      ids().find('tt0903747', cancelToken: cancel),
      throwsA(isA<DioException>()),
    );
  });
}
