import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../library/notifier.dart';
import '../../../player/session.dart';
import '../../../player/stream/torrent_playback.dart';
import '../../../torrents/route_status.dart';
import '../../components/network_settings_button.dart';
import '../../components/remote/remote.dart';
import 'elsewhere_stage.dart';
import 'player_actions.dart';
import 'player_ui.dart';
import 'recover_download.dart';
import 'route_problem.dart';
import 'stage_states.dart';
import 'switching_prompt.dart';

/// A torrent that failed to start, or nothing left to try. Yields to the
/// torrent picker, which is how the viewer answers it.
class PlayerFailure extends ConsumerWidget {
  const PlayerFailure({
    super.key,
    required this.session,
    required this.actions,
  });

  final PlayerSession session;
  final PlayerActions actions;

  /// Whether it has something to say.
  static bool shows(PlayerSession session, StreamStatus? stream) =>
      (session.queue == null && session.error != null) ||
      stream?.stage == StreamStage.switching ||
      stream?.stage == StreamStage.failed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ui = PlayerUiScope.of(context);
    return ValueListenableBuilder(
      valueListenable: actions.controls.status,
      builder: (context, stream, _) => ui.panel == PlayerPanel.torrents
          ? const SizedBox.shrink()
          : !shows(session, stream)
          ? const SizedBox.shrink()
          : PageFocus(autofocus: true, child: _content(ref, stream)),
    );
  }

  Widget _content(WidgetRef ref, StreamStatus? stream) {
    final local = actions.local;
    if (stream?.stage == StreamStage.switching) {
      // Which torrent to use is asked where it plays.
      if (local == null) return const SizedBox.shrink();
      return SwitchingPrompt(
        status: stream!,
        onChoose: local.chooseTorrent,
        onNow: local.engine.streaming.switchNow,
      );
    }
    final message = _problem(stream);
    if (message == null) return const SizedBox.shrink();
    final queue = session.queue;
    final skip = queue?.next == null ? null : actions.next;
    final choose = queue == null ? null : local?.chooseTorrent;
    final chooseLabel = (stream?.options?.candidates.length ?? 0) > 1
        ? 'Choose another torrent'
        : 'Search for torrents';
    if (local != null &&
        stream?.localFile != null &&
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
          onReady: () => unawaited(local.engine.reopen(entry.item)),
          onRetry: () => unawaited(local.engine.reopen(entry.item)),
          onBack: actions.close,
          onSkip: skip,
          onChoose: choose,
          chooseLabel: chooseLabel,
        );
      }
    }
    // Another torrent would wait on the same VPN or proxy.
    final route = stream?.usesRoute ?? false
        ? ref.watch(torrentRouteProblemProvider)
        : null;
    return PlaybackProblem(
      message: route ?? message,
      recovery: route == null
          ? null
          : NetworkSettingsButton(onOpen: actions.close),
      onBack: actions.leave,
      stop: actions.linked == null ? null : StopElsewhere(actions: actions),
      onSkip: skip,
      onChoose: route == null ? choose : null,
      chooseLabel: chooseLabel,
      onRetry: actions.controls.retry,
    );
  }

  String? _problem(StreamStatus? stream) {
    if (session.queue == null && session.error != null) {
      return "Couldn't find what to play for ${session.request.subject.title}. "
          'Check your connection and try again.';
    }
    if (stream?.stage != StreamStage.failed) return null;
    if (actions.local == null) return '${stream!.problem} Try again.';
    final tried = stream!.failed.length;
    return tried > 1
        ? '${stream.problem} $tried torrents couldn’t start. Choose another '
              'or try again.'
        : '${stream.problem} Try again or choose another torrent.';
  }
}
