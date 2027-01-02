import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../player/playback_controls.dart';
import '../../../player/focus_playback.dart';
import '../../../player/linked/linked_player.dart';
import '../../../settings/notifier.dart';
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
import 'center_feedback.dart';
import 'elsewhere_stage.dart';
import 'end_screen.dart';
import 'mini_chrome.dart';
import 'mini_status.dart';
import 'player_actions.dart';
import 'player_chrome.dart';
import 'player_dock.dart';
import 'player_ending.dart';
import 'player_failure.dart';
import 'player_input.dart';
import 'player_layout.dart';
import 'player_panels.dart';
import 'player_remote.dart';
import 'remote_scope.dart';
import 'player_picture.dart';
import 'player_pip.dart';
import 'player_ui.dart';
import 'stage_states.dart';
import 'nerd_stats.dart';

/// The full-window player: picture, captions and feedback beneath chrome
/// that hides while watching, with the end screen and failures on top. What it
/// does through [PlaybackControls.local] is left out for playback elsewhere.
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
  late final PlaybackControls controls = ref.read(playbackControlsProvider);
  @override
  late final actions = PlayerActions(
    controls: controls,
    ui: ui,
    view: ref.read(playerViewProvider.notifier),
  );

  /// Made once a TV remote is known to drive the app.
  PlayerRemote? _remote;

  /// Leaving this app stops only what plays in it.
  late final FocusPlayback? _focusPlayback = switch (controls.local?.engine) {
    final engine? => FocusPlayback(
      isPlaying: () => engine.state.playing,
      pause: engine.player.pause,
      play: engine.intent.resume,
    ),
    null => null,
  };

  /// The session last told of; null once it closes.
  PlayerSession? _latest;

  /// Kept once it closes, so the page fades out as it was whatever opens next.
  PlayerView _view = PlayerView.full;

  /// Kept so the page can finish fading out after the session closes.
  PlayerSession? _session;

  /// Pop-out is for watching while elsewhere, so it plays on, as does what
  /// the viewer started from the lock screen.
  bool get _pauseOnFocusLoss =>
      ref.read(settingsProvider).streaming.pausesWhenAway &&
      ref.read(playerViewProvider) != PlayerView.popOut &&
      controls.local?.engine.intent.outside != true;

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
    _session = _latest = controls.session.value;
    controls.running.addListener(_runningChanged);
    controls.completed.addListener(onCompleted);
    controls.session.addListener(_sessionChanged);
    controls.status.addListener(_syncCovered);
    if (controls.local case final local?) {
      controls.position.addListener(onCreditsPosition);
      local.engine.intent.allowed = _canAutoplay;
      _subscriptions.addAll(listenToPip());
    } else {
      // Already under way when this page opens.
      ui
        ..playing = controls.running.value
        ..pinned = true;
      if (controls.completed.value) onCompleted();
      if (actions.linked case final linked?) {
        _subscriptions.add(linked.problems.listen(_showProblem));
      }
    }
    ui.wake();
  }

  void _showProblem(String problem) =>
      ui.flash(PlayerFeedback(Icons.info_outline_rounded, label: problem));

  void _runningChanged() {
    ui.playing = controls.running.value;
    syncPip();
  }

  void _sessionChanged() {
    final before = _latest, now = _latest = controls.session.value;
    if (!mounted) return;
    setState(() => _session = now ?? _session);
    if (now?.current?.id != before?.current?.id && now?.current != null) {
      _remote
        ?..scrub.reset()
        ..focus.forget();
      itemChanged();
    }
    _syncCovered();
    if ((now == null) != (before == null) ||
        (now?.queue?.next == null) != (before?.queue?.next == null)) {
      syncPip();
    }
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
          controls.local != null &&
          controls.status.value?.stage == StreamStage.streaming,
    )..scrub.addListener(_syncCovered);
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncCovered());
  }

  @override
  void endedChanged() => _syncCovered();

  /// Before what covers the picture is built, so it finds focus let go.
  void _syncCovered() {
    if (!mounted || _remote == null) return;
    final session = _session;
    // Scrubbing back from the end brings the seek bar up over it.
    ui.covered =
        (ended && !_remote!.scrub.active) ||
        (session != null &&
            PlayerFailure.shows(session, controls.status.value));
  }

  @override
  void dispose() {
    controls.running.removeListener(_runningChanged);
    controls.completed.removeListener(onCompleted);
    controls.position.removeListener(onCreditsPosition);
    controls.session.removeListener(_sessionChanged);
    controls.status.removeListener(_syncCovered);
    _remote?.dispose();
    if (controls.local case final local?) {
      local.engine.intent.allowed = () => false;
      unawaited(PictureInPicture.instance.sync(null));
    }
    unawaited(ScreenRotation.release());
    _focusPlayback?.dispose();
    for (final s in _subscriptions) {
      s.cancel();
    }
    _focus.dispose();
    ui.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final local = actions.local;
    // Kept alive while the page is mounted: what it controls, which may no
    // longer be what a new page would, and skip detection.
    if (local != null) {
      ref.watch(localControlsProvider);
      ref.watch(skipDetectionProvider);
      // Settings may close while a timer stays armed.
      ref.watch(sleepTimerProvider);
    } else {
      ref.watch(linkedControlsProvider);
    }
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
      if (lifecycle == AppLifecycleState.resumed) {
        local?.engine.intent.outside = false;
      }
      unawaited(
        _focusPlayback
            ?.change(lifecycle, enabled: _pauseOnFocusLoss && _away(lifecycle))
            .then((_) => local!.engine.intent.release()),
      );
    });
    final remote = _remote;
    final current = ref.watch(playerViewProvider);
    final view = _latest == null ? _view : _view = current;
    final full = view == PlayerView.full;
    final session = _session;
    if (session == null) return const ColoredBox(color: Colors.black);
    final queue = session.queue;
    final next = queue?.next;
    // Android draws its own controls on a popped-out player.
    final ownMini =
        !full &&
        !(view == PlayerView.popOut &&
            PictureInPicture.instance.systemControls);
    return PopScope(
      // Docked, Back belongs to the app beneath.
      canPop: view == PlayerView.mini,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(remote?.back() ?? actions.systemBack());
      },
      // Over the picture everything is dark, in the light theme too.
      child: Theme(
        data: full ? ImageOverlayContext.themeOf(context) : Theme.of(context),
        child: PlayerUiScope(
          ui: ui,
          child: PlayerRemoteScope(
            remote: remote,
            child: PlayerLayoutScope(
              child: ExcludeFocus(
                // A remote has no pointer to reach the docked card's controls.
                excluding:
                    view == PlayerView.mini &&
                    context.input != InputMode.remote,
                child: PlayerShortcuts(
                  enabled: view != PlayerView.mini,
                  remote: remote,
                  actions: actions,
                  focusNode: _focus,
                  child: ColoredBox(
                    color: Colors.black,
                    // The open panel is a sidebar where there is room.
                    child: ListenableBuilder(
                      listenable: ui,
                      builder: (context, stage) => PlayerDock(
                        panel: full && !context.playerLayout.settingsPopup(ui)
                            ? openPlayerPanel(
                                ui: ui,
                                session: session,
                                actions: actions,
                              )
                            : null,
                        child: stage!,
                      ),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          PlayerPicture(
                            actions: actions,
                            full: full,
                            item: session.current,
                          ),
                          ValueListenableBuilder<bool>(
                            valueListenable: controls.buffering,
                            builder: (context, buffering, _) =>
                                BufferingIndicator(
                                  buffering: buffering && !ended,
                                  // The engine distinguishes intentional pauses from
                                  // cache and seek waits, including paused seeks.
                                  playing: true,
                                ),
                          ),
                          if (full) const CenterFeedback(),
                          if (local != null)
                            PlayerOpeningCover(
                              engine: local.engine,
                              session: session,
                              full: full,
                            ),
                          if (!full)
                            MiniStatus(controls: controls, session: session),
                          if (ownMini)
                            MiniChrome(
                              actions: actions,
                              item: session.current,
                              hasNext: next != null,
                              resolvingNext: session.resolving && next == null,
                              poppedOut: view == PlayerView.popOut,
                            ),
                          if (local != null &&
                              ownMini &&
                              next != null &&
                              !ended)
                            Align(
                              alignment: Alignment.bottomCenter,
                              child: Padding(
                                padding: const EdgeInsets.all(Space.s4),
                                child: CancelNext(
                                  controls: controls,
                                  small: true,
                                ),
                              ),
                            ),
                          if (ended && full)
                            EndScreen(
                              key: ValueKey(session.current?.id),
                              next: next,
                              upcoming: queue?.upcoming,
                              resolving: session.resolving && next == null,
                              error: session.error,
                              onRetry: controls.retryNext,
                              onPlayNext: actions.next,
                              onReplay: replay,
                              onBack: actions.leave,
                              stop: actions.linked == null
                                  ? null
                                  : StopElsewhere(actions: actions),
                            ),
                          // Above the end screen, as on YouTube: scrub back or leave.
                          if (full)
                            PlayerChrome(
                              session: session,
                              actions: actions,
                              ended: ended,
                            ),
                          // Kept in every view, so a recording runs on while
                          // the player is docked or popped out.
                          if (local != null)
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
                                          engine: local.engine,
                                          title:
                                              session.queue?.current.label ??
                                              'Sentorr',
                                          visible: ui.statsVisible,
                                          onToggle: ui.toggleStats,
                                          onRecordingChanged:
                                              ui.setStatsRecording,
                                        ),
                                      )
                                    : const SizedBox.shrink(),
                              ),
                            ),
                          if (full)
                            PlayerFailure(session: session, actions: actions),
                        ],
                      ),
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
}
