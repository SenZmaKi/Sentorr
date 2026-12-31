import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../../../player/engine.dart';
import '../../../player/focus_playback.dart';
import '../../../settings/notifier.dart';
import '../../../player/queue_builder.dart';
import '../../../player/session.dart';
import '../../../player/sleep_timer.dart';
import '../../../player/stream/torrent_playback.dart';
import '../../../shared/app_lifecycle.dart';
import '../../../skip/provider.dart';
import '../../shared/picture_in_picture.dart';
import '../../shared/player_view.dart';
import '../../shared/screen_rotation.dart';
import '../../shared/layout/adaptive.dart';
import '../../shared/theme/theme.dart';
import 'cancel_next.dart';
import 'captions_view.dart';
import 'center_feedback.dart';
import 'end_screen.dart';
import 'mini_chrome.dart';
import 'mini_status.dart';
import 'player_actions.dart';
import 'player_chrome.dart';
import 'player_dock.dart';
import 'player_ending.dart';
import 'player_failure.dart';
import 'route_problem.dart';
import 'player_input.dart';
import 'player_layout.dart';
import 'player_panels.dart';
import 'player_remote.dart';
import 'remote_scope.dart';
import 'player_pip.dart';
import 'player_ui.dart';
import 'player_value.dart';
import 'stage_states.dart';
import 'nerd_stats.dart';
import 'torrent_stats.dart';

/// The full-window player: picture, captions and feedback beneath chrome
/// that hides while watching, with the end screen and failures on top.
class PlayerPage extends ConsumerStatefulWidget {
  const PlayerPage({super.key});

  @override
  ConsumerState<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends ConsumerState<PlayerPage>
    with PlayerEnding, PlayerPip {
  @override
  final ui = PlayerUi();
  final _focus = FocusNode(debugLabel: 'Player');
  final _subscriptions = <StreamSubscription<Object?>>[];
  @override
  late final PlaybackEngine engine = ref.read(playbackEngineProvider);
  @override
  late final actions = PlayerActions(
    engine: engine,
    session: ref.read(playerSessionProvider.notifier),
    ui: ui,
    view: ref.read(playerViewProvider.notifier),
  );

  /// Made once a TV remote is known to drive the app.
  PlayerRemote? _remote;

  late final _focusPlayback = FocusPlayback(
    isPlaying: () => engine.state.playing,
    pause: engine.player.pause,
    play: engine.intent.resume,
  );

  /// Kept so the page can finish fading out after the session closes.
  PlayerSession? _session;

  /// Pop-out is for watching while elsewhere, so it plays on.
  bool get _pauseOnFocusLoss =>
      ref.read(settingsProvider).streaming.pauseOnFocusLoss &&
      ref.read(playerViewProvider) != PlayerView.popOut;

  /// Whether [lifecycle] means the viewer left. Android is briefly inactive
  /// on its way into picture-in-picture, before the window says it opened,
  /// so there only being hidden counts.
  bool _away(AppLifecycleState lifecycle) =>
      lifecycle != AppLifecycleState.resumed &&
      !(PictureInPicture.instance.systemControls &&
          lifecycle == AppLifecycleState.inactive);

  bool _canAutoplay() =>
      !_pauseOnFocusLoss || !_away(ref.read(AppLifecycleNotifier.provider));

  @override
  void initState() {
    super.initState();
    _session = ref.read(playerSessionProvider);
    engine.intent.allowed = _canAutoplay;
    final s = engine.stream;
    _subscriptions.addAll([
      s.playing.listen((playing) {
        ui.playing = playing;
        syncPip();
      }),
      s.completed.listen(onCompleted),
      s.position.listen(onCreditsPosition),
      ...listenToPip(),
    ]);
    engine.streaming.status.addListener(_syncCovered);
    ui.wake();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_remote != null || context.input != InputMode.remote) return;
    _remote = PlayerRemote(
      actions: actions,
      picture: _focus,
      isFull: () => mounted && ref.read(playerViewProvider) == PlayerView.full,
      isPlayable: () =>
          engine.streaming.status.value?.stage == StreamStage.streaming,
    )..scrub.addListener(_syncCovered);
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncCovered());
  }

  @override
  void endedChanged() => _syncCovered();

  /// Before what covers the picture is built, so it finds focus let go.
  void _syncCovered() {
    if (!mounted || _remote == null) return;
    final session = ref.read(playerSessionProvider) ?? _session;
    // Scrubbing back from the end brings the seek bar up over it.
    ui.covered =
        (ended && !_remote!.scrub.active) ||
        (session != null &&
            PlayerFailure.shows(session, engine.streaming.status.value));
  }

  @override
  void dispose() {
    engine.streaming.status.removeListener(_syncCovered);
    _remote?.dispose();
    engine.intent.allowed = () => false;
    unawaited(PictureInPicture.instance.sync(null));
    unawaited(ScreenRotation.release());
    _focusPlayback.dispose();
    for (final s in _subscriptions) {
      s.cancel();
    }
    _focus.dispose();
    ui.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Keep the engine and skip detection alive while the page is mounted.
    ref.watch(playbackEngineProvider);
    ref.watch(skipDetectionProvider);
    // Settings may close while a timer stays armed.
    ref.watch(sleepTimerProvider);
    ref.listen(playerSessionProvider.select((s) => s?.current?.id), (_, id) {
      if (id == null) return;
      _remote?.scrub.reset();
      itemChanged();
    });
    ref.listen(
      playerSessionProvider.select((s) => (s?.queue == null, s?.error)),
      (_, _) => _syncCovered(),
    );
    ref.listen(
      playerSessionProvider.select((s) => (s != null, s?.queue?.next != null)),
      (_, _) => syncPip(),
    );
    ref.listen(playerViewProvider, (_, view) {
      _remote?.scrub.cancel();
      // Keys belong to the player again once it fills the app.
      if (view != PlayerView.mini) {
        // ExcludeFocus must rebuild before this node can accept focus.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && ref.read(playerViewProvider) != PlayerView.mini) {
            _focus.requestFocus();
          }
        });
      }
    });
    ref.listen(AppLifecycleNotifier.provider, (_, lifecycle) {
      settlePip(lifecycle);
      unawaited(
        _focusPlayback
            .change(lifecycle, enabled: _pauseOnFocusLoss && _away(lifecycle))
            .then((_) => engine.intent.release()),
      );
    });
    final remote = _remote;
    final view = ref.watch(playerViewProvider);
    final full = view == PlayerView.full;
    final session = _session = ref.watch(playerSessionProvider) ?? _session;
    if (session == null) return const ColoredBox(color: Colors.black);
    final queue = session.queue;
    final next = queue?.next;
    // Android draws its own controls on a popped-out player.
    final ownMini =
        !full &&
        !(view == PlayerView.popOut &&
            PictureInPicture.instance.systemControls);
    final p = engine.player;
    final subtitleStyle = ref.watch(
      settingsProvider.select((s) => s.streaming.subtitleStyle),
    );

    final video = Video(
      controller: engine.video,
      controls: NoVideoControls,
      // Sentorr owns focus pausing, including inactive and pop-out behavior.
      pauseUponEnteringBackgroundMode: false,
      resumeUponEnteringForegroundMode: false,
      fill: Colors.black,
      subtitleViewConfiguration: const SubtitleViewConfiguration(
        visible: false,
      ),
    );
    return PopScope(
      // Docked, Back belongs to the app beneath.
      canPop: view == PlayerView.mini,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(remote?.back() ?? actions.systemBack());
      },
      child: PlayerUiScope(
        ui: ui,
        child: PlayerRemoteScope(
          remote: remote,
          child: PlayerLayoutScope(
            child: ExcludeFocus(
              // A remote has no pointer to reach the docked card's controls.
              excluding:
                  view == PlayerView.mini && context.input != InputMode.remote,
              child: PlayerShortcuts(
                enabled: view != PlayerView.mini,
                remote: remote,
                actions: actions,
                focusNode: _focus,
                child: ColoredBox(
                  color: Colors.black,
                  // Wide players dock the open panel beside the picture.
                  child: ListenableBuilder(
                    listenable: ui,
                    builder: (context, stage) => PlayerDock(
                      panel: full && !ui.settingsPopup
                          ? openPlayerPanel(
                              ui: ui,
                              session: session,
                              engine: engine,
                              actions: actions,
                            )
                          : null,
                      child: stage!,
                    ),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        if (full)
                          StageGestures(actions: actions, child: video)
                        else
                          video,
                        ListenableBuilder(
                          listenable: ui,
                          builder: (context, _) => CaptionsView(
                            player: p,
                            captions: engine.streaming.subtitles,
                            lifted: full && ui.controlsVisible,
                            compact: !full,
                            style: subtitleStyle,
                          ),
                        ),
                        ValueListenableBuilder<bool>(
                          valueListenable: engine.buffering,
                          builder: (context, buffering, _) => BufferingIndicator(
                            buffering: buffering && !ended,
                            // The engine distinguishes intentional pauses from
                            // cache and seek waits, including paused seeks.
                            playing: true,
                          ),
                        ),
                        if (full) const CenterFeedback(),
                        ValueListenableBuilder(
                          valueListenable: engine.streaming.status,
                          builder: (context, stream, _) => PlayerValue(
                            stream: p.stream.width,
                            initial: p.state.width,
                            builder: (context, width) => AnimatedSwitcher(
                              duration: const Duration(milliseconds: 450),
                              child:
                                  (width == null ||
                                          width <= 0 ||
                                          stream?.stage !=
                                              StreamStage.streaming) &&
                                      stream?.stage != StreamStage.failed
                                  ? IgnorePointer(
                                      child: StreamOpeningCover(
                                        stream: stream,
                                        subject:
                                            session.current?.title ??
                                            session.request.subject,
                                        label: !full
                                            ? ''
                                            : queue == null &&
                                                  session.error == null
                                            ? _resolvingLabel(session.request)
                                            : streamLabel(stream),
                                      ),
                                    )
                                  : const SizedBox.shrink(),
                            ),
                          ),
                        ),
                        if (!full) MiniStatus(engine: engine, session: session),
                        if (ownMini)
                          MiniChrome(
                            player: p,
                            actions: actions,
                            item: session.current,
                            hasNext: next != null,
                            resolvingNext: session.resolving && next == null,
                            poppedOut: view == PlayerView.popOut,
                          ),
                        if (ownMini && next != null && !ended)
                          Align(
                            alignment: Alignment.bottomCenter,
                            child: Padding(
                              padding: const EdgeInsets.all(Space.s4),
                              child: CancelNext(engine: engine, small: true),
                            ),
                          ),
                        if (ended && full)
                          EndScreen(
                            key: ValueKey(session.current?.id),
                            next: next,
                            upcoming: queue?.upcoming,
                            resolving: session.resolving && next == null,
                            error: session.error,
                            onRetry: actions.session.retryNext,
                            onPlayNext: actions.next,
                            onReplay: replay,
                            onBack: actions.close,
                          ),
                        // Above the end screen, as on YouTube: scrub back or leave.
                        if (full)
                          PlayerChrome(
                            session: session,
                            engine: engine,
                            actions: actions,
                            ended: ended,
                          ),
                        // Kept in every view, so a recording runs on while
                        // the player is docked or popped out.
                        Offstage(
                          key: const ValueKey('stats'),
                          offstage: !full,
                          child: ListenableBuilder(
                            listenable: ui,
                            builder: (context, _) =>
                                ui.statsVisible || ui.statsRecording
                                ? ExcludeFocus(
                                    // A remote's focus stays in what is over it.
                                    excluding:
                                        remote != null &&
                                        (ui.panel != PlayerPanel.none ||
                                            ui.covered),
                                    child: NerdStats(
                                      engine: engine,
                                      title:
                                          session.queue?.current.label ??
                                          'Sentorr',
                                      visible: ui.statsVisible,
                                      onToggle: ui.toggleStats,
                                      onRecordingChanged: ui.setStatsRecording,
                                    ),
                                  )
                                : const SizedBox.shrink(),
                          ),
                        ),
                        if (full)
                          PlayerFailure(
                            session: session,
                            engine: engine,
                            actions: actions,
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  String _resolvingLabel(PlayRequest request) => switch (request) {
    PlayTitle(:final title) => 'Finding the first episode of ${title.title}',
    PlayEpisode() => 'Starting ${request.subject.title}',
  };
}
