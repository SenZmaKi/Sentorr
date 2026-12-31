import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/app/services.dart';
import 'package:sentorr/imdb/models.dart';
import 'package:sentorr/player/engine.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/player/queue_builder.dart';
import 'package:sentorr/player/session.dart';
import 'package:sentorr/player/stream/offline_source.dart';
import 'package:sentorr/player/warm/provider.dart';
import 'package:sentorr/player/warm/warm_playback.dart';
import 'package:sentorr/player/warm/warm_request.dart';
import 'package:sentorr/settings/models.dart';
import 'package:sentorr/watching/notifier.dart';

import '../support/fake_following.dart';
import '../support/fake_history.dart';
import '../support/fake_imdb.dart';
import '../support/fake_library.dart';
import '../support/fake_lists.dart';
import '../support/fake_paths.dart';
import '../support/fake_playback.dart';
import '../support/warm_engine.dart';

const _minute = Duration(minutes: 1);

WarmRequest _request(int id, {Duration position = _minute}) => WarmRequest(
  PlaybackItem(
    title: ImdbTitle(id: 'tt$id', title: 'Film $id'),
  ),
  PeerFile(Uri.parse('http://127.0.0.1/$id'), 'MacBook'),
  position: position,
);

PlayerSession _session(WarmRequest request) => PlayerSession(
  request: PlayTitle(request.item.title),
  queue: PlayQueue(
    items: [request.item],
    index: 0,
    kind: QueueKind.recommendations,
  ),
  source: request.source,
  sourceItem: request.item.id,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late List<WarmTestEngine> engines;
  late WarmPlayback warm;
  Completer<void>? opening;
  var failOpen = false;
  String? refusal;

  WarmPlayback holder({Duration lifetime = _minute}) => WarmPlayback(
    refusal: () => refusal,
    lifetime: lifetime,
    claimTimeout: const Duration(milliseconds: 50),
    create: (_, _) {
      final engine = WarmTestEngine();
      engine.native
        ..gate = opening
        ..failOpen = failOpen;
      engines.add(engine);
      return engine;
    },
  );

  setUp(() {
    engines = [];
    opening = null;
    failOpen = false;
    refusal = null;
    warm = holder();
  });
  tearDown(() async {
    await warm.close();
    for (final engine in engines) {
      await engine.dispose();
    }
  });

  test('the player takes what is prepared and plays on from the end', () async {
    final request = _request(1);
    final history = MemoryWatchHistory();
    final paths = await temporaryAppPaths();
    final container = ProviderContainer(
      overrides: [
        appPathsProvider.overrideWithValue(paths),
        initialSettingsProvider.overrideWithValue(const AppSettings()),
        imdbRepositoryProvider.overrideWithValue(FakeImdbRepository()),
        ...watchHistoryOverrides(const [], history),
        ...followedSeriesOverrides(),
        ...watchListsOverrides(),
        ...libraryOverrides(),
        warmPlaybackProvider.overrideWithValue(warm),
      ],
    );
    addTearDown(container.dispose);

    expect(await warm.warm(request), isTrue);
    expect(warm.state.value!.position, _minute);
    final prepared = engines.single;
    // Even a stray press or a resume cannot make it sound.
    await prepared.intent.play();
    await prepared.intent.resume();
    await settlePlayback();
    expect(prepared.native.played, isFalse);
    expect(container.read(watchHistoryProvider), isEmpty);

    container
        .read(playerSessionProvider.notifier)
        .play(
          PlayTitle(request.item.title),
          queue: _session(request).queue,
          source: request.source,
          start: const Duration(minutes: 2),
        );
    final open = container.listen(playbackEngineProvider, (_, _) {});
    expect(open.read(), same(prepared));
    await settlePlayback();
    expect(prepared.native.opened, hasLength(1), reason: 'not opened again');
    expect(prepared.native.seeks, [const Duration(minutes: 2)]);
    expect(prepared.state.playing, isTrue);
    expect(warm.state.value, isNull);
    await prepared.pausedAndSaved();
    expect(
      container.read(watchHistoryProvider).single.position,
      const Duration(minutes: 2),
    );
  });

  test('another session, or a player that opens, drops it', () async {
    expect(await warm.warm(_request(1)), isTrue);
    expect(warm.adopt(_session(_request(2))), isNull);
    await settlePlayback();
    expect(engines.single.disposed, isTrue);
    expect(warm.state.value, isNull);

    expect(await warm.warm(_request(1)), isTrue);
    warm.sessionChanged(_session(_request(2)));
    await settlePlayback();
    expect(engines.last.disposed, isTrue);

    // The right session, whose player never took it.
    final request = _request(3);
    expect(await warm.warm(request), isTrue);
    warm.sessionChanged(_session(request));
    await settlePlayback();
    expect(engines.last.disposed, isFalse);
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(engines.last.disposed, isTrue);
  });

  test('unused, it closes in time, and asking again keeps it', () async {
    warm = holder(lifetime: const Duration(milliseconds: 200));
    expect(await warm.warm(_request(1)), isTrue);
    await Future<void>.delayed(const Duration(milliseconds: 120));
    expect(
      await warm.warm(_request(1, position: const Duration(minutes: 3))),
      isTrue,
    );
    expect(engines, hasLength(1));
    expect(warm.state.value!.position, const Duration(minutes: 3));
    await Future<void>.delayed(const Duration(milliseconds: 120));
    expect(engines.single.disposed, isFalse);
    await Future<void>.delayed(const Duration(milliseconds: 120));
    expect(engines.single.disposed, isTrue);
    expect(warm.state.value, isNull);
  });

  test('of two at once the last stays, and a dropped one never does', () async {
    opening = Completer();
    final first = warm.warm(_request(1));
    await settlePlayback();
    final second = warm.warm(_request(2)), third = warm.warm(_request(3));
    opening!.complete();
    expect(await Future.wait([first, second, third]), [false, false, true]);
    expect(engines, hasLength(2), reason: 'the second never opened');
    expect(engines.first.disposed, isTrue);
    expect(warm.state.value!.request.item.id, 'tt3');

    opening = Completer();
    final cancelled = warm.warm(_request(4));
    await settlePlayback();
    unawaited(warm.drop());
    opening!.complete();
    expect(await cancelled, isFalse);
    await settlePlayback();
    expect(engines.every((e) => e.disposed), isTrue);
    expect(warm.state.value, isNull);
  });

  test('a failure says why and leaves nothing open', () async {
    failOpen = true;
    expect(await warm.warm(_request(1)), isFalse);
    await settlePlayback();
    expect(warm.state.value!.stage, WarmStage.failed);
    expect(warm.state.value!.problem, isNotEmpty);
    expect(engines.single.disposed, isTrue);
    // Playback here goes on as if nothing had been tried.
    expect(warm.adopt(_session(_request(1))), isNull);

    failOpen = false;
    refusal = 'Something else plays here.';
    expect(await warm.warm(_request(1)), isFalse);
    expect(engines, hasLength(1));
    expect(warm.state.value!.problem, refusal);
  });

  test(
    'taken before it is ready, it starts only at the new position',
    () async {
      opening = Completer();
      final request = _request(1);
      final ready = warm.warm(request);
      await settlePlayback();
      final session = PlayerSession(
        request: PlayTitle(request.item.title),
        queue: _session(request).queue,
        source: request.source,
        sourceItem: request.item.id,
        starts: {request.item.id: const Duration(minutes: 5)},
      );
      final engine = warm.adopt(session)!;
      expect(await ready, isFalse);
      expect(engine.intent.playing, isTrue, reason: 'it is about to play');
      opening!.complete();
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(engines.single.native.opened, hasLength(1));
      expect(engines.single.native.seeks, [const Duration(minutes: 5)]);
      expect(engine.state.playing, isTrue);
    },
  );
}

extension on WarmTestEngine {
  Future<void> pausedAndSaved() async {
    await intent.pause();
    await settlePlayback();
  }
}
