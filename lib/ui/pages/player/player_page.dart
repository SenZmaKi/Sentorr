import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../../../player/engine.dart';
import '../../../library/notifier.dart';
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
import 'captions_view.dart';
import 'center_feedback.dart';
import 'end_screen.dart';
import 'mini_chrome.dart';
import 'player_actions.dart';
import 'player_chrome.dart';
import 'player_dock.dart';
import 'player_input.dart';
import 'player_layout.dart';
import 'player_panels.dart';
import 'player_ui.dart';
import 'player_value.dart';
import 'stage_states.dart';
import 'recover_download.dart';
import 'nerd_stats.dart';
import 'switching_prompt.dart';
import 'torrent_stats.dart';

/// The full-window player: picture, captions and feedback beneath chrome
/// that hides while watching, with the end screen and failures on top.
class PlayerPage extends ConsumerStatefulWidget {
  const PlayerPage({super.key});

  @override
  ConsumerState<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends ConsumerState<PlayerPage> {
  final _ui = PlayerUi();
  final _focus = FocusNode(debugLabel: 'Player');
  final _subscriptions = <StreamSubscription<Object?>>[];
  late final PlaybackEngine _engine = ref.read(playbackEngineProvider);
  late final _actions = PlayerActions(
    engine: _engine,
    session: ref.read(playerSessionProvider.notifier),
    ui: _ui,
    view: ref.read(playerViewProvider.notifier),
  );

  late final _focusPlayback = FocusPlayback(
    isPlaying: () => _engine.state.playing,
    pause: _engine.player.pause,
    play: _engine.player.play,
  );

  /// Kept so the page can finish fading out after the session closes.
  PlayerSession? _session;
  bool _ended = false;
  bool _recoveryPaused = false;

  bool get _pauseOnFocusLoss =>
      ref.read(settingsProvider).streaming.pauseOnFocusLoss &&
      ref.read(playerViewProvider) != PlayerView.popOut &&
      !PictureInPicture.instance.systemControls;

  bool _canAutoplay() =>
      !ref.read(sleepTimerProvider.notifier).holdsAutoplay &&
      (!_recoveryPaused ||
          ref.read(playerSessionProvider)?.autoplay != false) &&
      (!_pauseOnFocusLoss ||
          ref.read(AppLifecycleNotifier.provider) == AppLifecycleState.resumed);

  @override
  void initState() {
    super.initState();
    _session = ref.read(playerSessionProvider);
    _recoveryPaused = _session?.autoplay == false;
    _engine.streaming.canAutoplay = _canAutoplay;
    final s = _engine.stream;
    _subscriptions.addAll([
      s.playing.listen((playing) {
        if (playing) _recoveryPaused = false;
        _ui.playing = playing;
        _syncPip();
      }),
      s.completed.listen(_onCompleted),
      s.position.listen(_creditsRolling),
      PictureInPicture.instance.actions.listen(_onPipAction),
      PictureInPicture.instance.changes
          .where((active) => !active)
          .listen((_) => _awaitPipOutcome()),
    ]);
    _ui.wake();
  }

  /// The window closing is either the viewer expanding it, which brings the
  /// app back to the foreground, or dismissing it, which sends the app to
  /// the background: the next lifecycle change says which.
  bool _pipClosing = false;

  void _awaitPipOutcome() {
    final lifecycle = ref.read(AppLifecycleNotifier.provider);
    if (lifecycle == AppLifecycleState.resumed) return;
    _pipClosing = true;
    Future<void>.delayed(const Duration(seconds: 2), () => _pipClosing = false);
  }

  void _settlePipOutcome(AppLifecycleState lifecycle) {
    if (!_pipClosing || lifecycle == AppLifecycleState.inactive) return;
    _pipClosing = false;
    if (lifecycle != AppLifecycleState.resumed) {
      unawaited(_engine.player.pause());
    }
  }

  void _onPipAction(PipAction action) {
    switch (action) {
      case PipAction.previous:
        _actions.previous();
      case PipAction.playPause:
        _actions.togglePlay(acknowledge: false);
      case PipAction.next:
        _actions.next();
    }
  }

  /// Keeps the OS window's buttons in step, and lets leaving the app while
  /// playing open it.
  void _syncPip() {
    final session = ref.read(playerSessionProvider);
    unawaited(
      PictureInPicture.instance.sync(
        session == null
            ? null
            : PipControls(
                playing: _engine.state.playing,
                hasNext: session.queue?.next != null,
              ),
      ),
    );
  }

  void _onCompleted(bool completed) {
    if (!mounted) return;
    if (!completed) {
      if (_ended) setState(() => _ended = false);
      return;
    }
    // Advancing at credits changes the queue before the old file stops.
    // Its final completion event must not advance the replacement too.
    if (_engine.streaming.item?.id !=
        ref.read(playerSessionProvider)?.current?.id) {
      return;
    }
    final claimed = ref.read(sleepTimerProvider.notifier).consumeEndOfItem();
    final hasNext = ref.read(playerSessionProvider)?.queue?.next != null;
    // The Up next card already counted down the closing seconds, so the
    // next item simply starts. The end screen is only for when the viewer
    // waved the card away, the sleep timer claimed the ending, or nothing
    // follows.
    final autoPlay = ref.read(settingsProvider).skip.autoPlayNext;
    if (!claimed && hasNext && autoPlay && !_ui.upNextDismissed) {
      _actions.next();
      return;
    }
    setState(() => _ended = true);
  }

  /// Item already advanced past its credits, so a late position event
  /// cannot skip a second item.
  String? _advancedFrom;

  /// With credits detected, the next item starts once the credits
  /// countdown ends instead of waiting for the file to end.
  void _creditsRolling(Duration position) {
    if (!mounted || _ui.upNextDismissed) return;
    final session = ref.read(playerSessionProvider);
    final current = session?.current?.id;
    if (current == null || current == _advancedFrom) return;
    if (session?.queue?.next == null) return;
    // The sleep timer stops at the end of this item instead.
    if (ref.read(sleepTimerProvider)?.endOfItem == true) return;
    final detection = ref.read(skipDetectionProvider);
    if (!detection.ready) return;
    final at = _ui.credits.nextItemAt(
      detection.segments.value,
      ref.read(settingsProvider).skip,
      position,
      duration: _engine.state.duration,
      seekGeneration: _engine.seekGeneration,
      // Compact layouts, mini players and open panels hide Up next.
      // Keep playing until the end unless the viewer can dismiss it.
      offered:
          ref.read(playerViewProvider) == PlayerView.full &&
          context.playerLayout.showUpNextCard &&
          _ui.panel == PlayerPanel.none,
    );
    if (at == null || position < at) return;
    _advancedFrom = current;
    _actions.next();
  }

  void _replay() {
    setState(() => _ended = false);
    unawaited(_engine.seek(Duration.zero));
    unawaited(_engine.player.play());
  }

  @override
  void dispose() {
    unawaited(PictureInPicture.instance.sync(null));
    unawaited(ScreenRotation.release());
    _focusPlayback.dispose();
    for (final s in _subscriptions) {
      s.cancel();
    }
    _focus.dispose();
    _ui.dispose();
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
      _advancedFrom = null;
      setState(() => _ended = false);
      _ui.itemChanged();
    });
    ref.listen(
      playerSessionProvider.select((s) => (s != null, s?.queue?.next != null)),
      (_, _) => _syncPip(),
    );
    ref.listen(playerViewProvider, (_, view) {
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
      _settlePipOutcome(lifecycle);
      unawaited(_focusPlayback.change(lifecycle, enabled: _pauseOnFocusLoss));
    });
    final view = ref.watch(playerViewProvider);
    final full = view == PlayerView.full;
    final session = _session = ref.watch(playerSessionProvider) ?? _session;
    if (session == null) return const ColoredBox(color: Colors.black);
    final queue = session.queue;
    final next = queue?.next;
    final p = _engine.player;

    final video = Video(
      controller: _engine.video,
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
        if (!didPop) unawaited(_actions.back());
      },
      child: PlayerUiScope(
        ui: _ui,
        child: PlayerLayoutScope(
          child: ExcludeFocus(
            excluding: view == PlayerView.mini,
            child: PlayerShortcuts(
              actions: _actions,
              focusNode: _focus,
              child: ColoredBox(
                color: Colors.black,
                // Wide players dock the open panel beside the picture.
                child: ListenableBuilder(
                  listenable: _ui,
                  builder: (context, stage) => PlayerDock(
                    panel: full && !_ui.settingsPopup
                        ? openPlayerPanel(
                            ui: _ui,
                            session: session,
                            engine: _engine,
                            actions: _actions,
                          )
                        : null,
                    child: stage!,
                  ),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (full)
                        StageGestures(actions: _actions, child: video)
                      else
                        video,
                      ListenableBuilder(
                        listenable: _ui,
                        builder: (context, _) => CaptionsView(
                          player: p,
                          captions: _engine.streaming.subtitles,
                          lifted: full && _ui.controlsVisible,
                          compact: !full,
                        ),
                      ),
                      ValueListenableBuilder<bool>(
                        valueListenable: _engine.buffering,
                        builder: (context, buffering, _) => BufferingIndicator(
                          buffering: buffering && !_ended,
                          // The engine distinguishes intentional pauses from
                          // cache and seek waits, including paused seeks.
                          playing: true,
                        ),
                      ),
                      if (full) const CenterFeedback(),
                      ValueListenableBuilder(
                        valueListenable: _engine.streaming.status,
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
                                    child: OpeningCover(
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
                      if (!full &&
                          !(view == PlayerView.popOut &&
                              PictureInPicture.instance.systemControls))
                        MiniChrome(
                          player: p,
                          actions: _actions,
                          item: session.current,
                          hasNext: next != null,
                          resolvingNext: session.resolving && next == null,
                          poppedOut: view == PlayerView.popOut,
                        ),
                      if (_ended && full)
                        EndScreen(
                          key: ValueKey(session.current?.id),
                          next: next,
                          resolving: session.resolving && next == null,
                          error: session.error,
                          onRetry: _actions.session.retryNext,
                          onPlayNext: _actions.next,
                          onReplay: _replay,
                          onBack: _actions.close,
                        ),
                      // Above the end screen, as on YouTube: scrub back or leave.
                      if (full)
                        PlayerChrome(
                          session: session,
                          engine: _engine,
                          actions: _actions,
                          ended: _ended,
                        ),
                      if (full)
                        ListenableBuilder(
                          listenable: _ui,
                          builder: (context, _) =>
                              _ui.statsVisible || _ui.statsRecording
                              ? NerdStats(
                                  engine: _engine,
                                  title:
                                      session.queue?.current.label ?? 'Sentorr',
                                  visible: _ui.statsVisible,
                                  onToggle: _ui.toggleStats,
                                  onRecordingChanged: _ui.setStatsRecording,
                                )
                              : const SizedBox.shrink(),
                        ),
                      if (full)
                        ListenableBuilder(
                          listenable: Listenable.merge([
                            _ui,
                            _engine.streaming.status,
                          ]),
                          builder: (context, _) =>
                              _failure(session, _engine.streaming.status.value),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _retry() => ref.read(playerSessionProvider.notifier).retry();

  /// A torrent that failed to start, or nothing left to try. Yields to the
  /// torrent picker, which is how the viewer answers it.
  Widget _failure(PlayerSession session, StreamStatus? stream) {
    if (_ui.panel == PlayerPanel.torrents) return const SizedBox.shrink();
    final streaming = _engine.streaming;
    if (stream?.stage == StreamStage.switching) {
      return SwitchingPrompt(
        status: stream!,
        onChoose: _actions.chooseTorrent,
        onNow: streaming.switchNow,
      );
    }
    final message = _problem(session, stream);
    if (message == null) return const SizedBox.shrink();
    final queue = session.queue;
    final next = queue?.next;
    final others = (stream?.options?.candidates.length ?? 0) > 1;
    if (stream?.localFile != null &&
        stream?.peer == null &&
        session.current != null) {
      final entry = ref
          .watch(libraryProvider)
          .where(
            (e) => e.id == session.current!.id && e.path == stream!.localFile,
          )
          .firstOrNull;
      if (entry != null) {
        return LocalPlaybackProblem(
          key: ValueKey((entry.id, entry.path)),
          entry: entry,
          onReady: () => unawaited(_engine.reopen(entry.item)),
          onRetry: () => unawaited(_engine.reopen(entry.item)),
          onBack: _actions.close,
          onSkip: next == null ? null : _actions.next,
          onChoose: queue == null ? null : _actions.chooseTorrent,
          chooseLabel: others
              ? 'Choose another torrent'
              : 'Search for torrents',
        );
      }
    }
    return PlaybackProblem(
      message: message,
      onBack: _actions.close,
      onSkip: next == null ? null : _actions.next,
      onChoose: queue == null ? null : _actions.chooseTorrent,
      chooseLabel: others ? 'Choose another torrent' : 'Search for torrents',
      onRetry: queue == null
          ? _retry
          : () => unawaited(_engine.reopen(session.current!)),
    );
  }

  String? _problem(PlayerSession session, StreamStatus? stream) {
    if (session.queue == null && session.error != null) {
      return "Couldn't find what to play for ${session.request.subject.title}. "
          'Check your connection and try again.';
    }
    if (stream?.stage != StreamStage.failed) return null;
    final tried = stream!.failed.length;
    return tried > 1
        ? '${stream.problem} $tried torrents couldn’t start. Choose another '
              'or try again.'
        : '${stream.problem} Try again or choose another torrent.';
  }

  String _resolvingLabel(PlayRequest request) => switch (request) {
    PlayTitle(:final title) => 'Finding the first episode of ${title.title}',
    PlayEpisode() => 'Starting ${request.subject.title}',
  };
}
