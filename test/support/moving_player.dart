import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:sentorr/player/engine.dart';
import 'package:sentorr/player/playback_controls.dart';
import 'package:sentorr/player/queue_builder.dart';
import 'package:sentorr/player/session.dart';
import 'package:sentorr/player/stream/offline_source.dart';
import 'package:sentorr/player/warm/provider.dart';
import 'package:sentorr/player/warm/warm_playback.dart';
import 'package:sentorr/shared/app_lifecycle.dart';
import 'package:sentorr/sync/link/link.dart';
import 'package:sentorr/sync/move/offer.dart';
import 'package:sentorr/sync/move/offer_reader.dart';
import 'package:sentorr/sync/payload.dart';
import 'package:sentorr/sync/session/session_host.dart';
import 'package:sentorr/sync/session/shared_session.dart';

import 'fake_controls.dart';
import 'open_player.dart';
import 'page_engine.dart';
import 'fake_torrents.dart';
import 'warm_engine.dart';

/// A device's player: the real session, intent and warm playback over an
/// engine without a native one.
class MovingPlayer {
  /// With [page], the real controls and an engine the player page can show.
  MovingPlayer({this.page = false});

  final bool page;
  late final ProviderContainer container;

  /// Every engine made here, prepared ones too.
  final engines = <WarmTestEngine>[];

  /// The open player's.
  WarmTestEngine? engine;

  /// Applied to each engine as it is made.
  void Function(WarmTestEngine engine) prepare = (_) {};

  WarmTestEngine _engine() {
    final engine = page ? PageEngine() : WarmTestEngine();
    prepare(engine);
    engines.add(engine);
    return engine;
  }

  SessionHost get host => container.read(sessionHostProvider);
  PlayerSession? get session => container.read(playerSessionProvider);
  bool get plays => engine?.state.playing ?? false;
  bool get sounds => engines.any((e) => !e.disposed && e.state.playing);
  Duration get position => engine!.state.position;

  /// As the viewer pressing Play on [item] would.
  void play({
    Duration at = const Duration(minutes: 10),
    String? source,
    PlayRequest? request,
  }) {
    final opened = openPlayer(index: 1);
    container
        .read(playerSessionProvider.notifier)
        .play(
          request ?? opened.request,
          queue: opened.queue,
          start: at,
          source: PeerFile(
            Uri.parse('http://127.0.0.1/${source ?? 'mine'}'),
            'library',
          ),
        );
    // The page keeps them otherwise.
    if (page) return;
    final hold = container.listen(localControlsProvider, (_, _) {});
    late final ProviderSubscription<Object?> closing;
    closing = container.listen(playerSessionProvider, (_, now) {
      if (now != null) return;
      closing.close();
      Future.microtask(hold.close);
    });
  }

  void tick(Duration step) {
    for (final engine in engines) {
      if (engine.disposed || !engine.state.playing) continue;
      final at = engine.state.position + step;
      engine.native
        ..state = engine.native.state.copyWith(position: at)
        ..emitPosition(at);
    }
  }

  late final overrides = <Override>[
    AppLifecycleNotifier.provider.overrideWith(_InSight.new),
    playerSessionProvider.overrideWith(PlainSession.new),
    offerReaderProvider.overrideWith(PlainOffers.new),
    warmPlaybackProvider.overrideWith((ref) {
      final warm = WarmPlayback(
        refusal: () => ref.read(playerSessionProvider) == null
            ? null
            : 'Something else plays here.',
        create: (_, _) => _engine(),
      );
      ref.onDispose(warm.close);
      return warm;
    }),
    if (page)
      playbackEngineProvider.overrideWith(_open)
    else
      localControlsProvider.overrideWith((ref) {
        final controls = EngineControls(
          _open(ref),
          ref.read(playerSessionProvider.notifier),
          ref.read(playerSessionProvider)!,
        );
        ref
          ..listen(
            playerSessionProvider,
            (_, now) => controls.session.value = now,
          )
          ..onDispose(ref.read(sessionHostProvider).attach(controls))
          ..onDispose(controls.dispose);
        return controls;
      }),
  ];

  /// The prepared engine or a new one, playing what the session has.
  WarmTestEngine _open(Ref ref) {
    final session = ref.read(playerSessionProvider)!, item = session.current!;
    final engine = this.engine =
        ref.read(warmPlaybackProvider).adopt(session) as WarmTestEngine? ??
        _engine();
    engine.open(
      item,
      source: session.sourceFor(item.id),
      start: session.starts[item.id],
      requestKey: session.request,
    );
    engine.intent.wanted = session.autoplay;
    ref
      ..onDispose(engine.dispose)
      ..onDispose(() => this.engine = null);
    return engine;
  }
}

/// Always, and without asking a binding, which would fake the network.
class _InSight extends AppLifecycleNotifier {
  @override
  AppLifecycleState build() => AppLifecycleState.resumed;
}

/// Without the saved state and prepared torrents behind a real one.
class PlainSession extends PlayerSessionNotifier {
  @override
  void close() => state = null;
}

/// The media is the item itself; the rest is as the player has it.
class PlainOffers extends OfferReader {
  PlainOffers(this._ref) : super(_ref);
  final Ref _ref;

  @override
  Future<MoveOffer> offer(PlaybackControls controls) async => MoveOffer(
    media: PeerMedia(
      item: controls.session.value!.current!,
      size: 1000,
      name: 'video.mkv',
      release: fakeRelease(1),
      fileIndex: 0,
    ),
    anchor: PositionAnchor(
      position: await position(controls),
      rate: controls.running.value ? controls.speed.value : 0,
      at: _ref.read(linkHubProvider).now,
    ),
    duration: controls.duration.value,
    queue: controls.session.value!.queue,
  );
}

/// [FakeControls] that show and move a [WarmTestEngine].
class EngineControls extends FakeControls {
  EngineControls(this._engine, this._player, super.session) {
    _engine.intent.addListener(_read);
    _engine.streaming.status.addListener(_read);
    _positions = _engine.stream.position.listen((_) => _read());
    _read();
  }

  final WarmTestEngine _engine;
  final PlayerSessionNotifier _player;
  late final StreamSubscription<Duration> _positions;
  final _running = ValueNotifier(false);

  void _read() {
    playing.value = _engine.intent.playing;
    _running.value = _engine.state.playing;
    position.value = _engine.state.position;
    duration.value = _engine.state.duration;
    status.value = _engine.streaming.status.value;
  }

  @override
  LocalPlayback get local => LocalPlayback(_engine, _player);
  @override
  ValueListenable<bool> get running => _running;
  @override
  Future<void> play() => _engine.intent.play();
  @override
  Future<void> pause() => _engine.intent.pause();
  @override
  Future<void> seek(Duration position) => _engine.seek(position);
  @override
  void close() => _player.close();

  void dispose() {
    _engine.intent.removeListener(_read);
    _engine.streaming.status.removeListener(_read);
    _positions.cancel();
  }
}
