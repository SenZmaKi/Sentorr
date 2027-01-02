import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../player/engine.dart';
import '../../../player/models.dart';
import '../../../player/queue_builder.dart';
import '../../../player/session.dart';
import '../../../player/stream/torrent_playback.dart';
import '../../../player/subtitle_rendering.dart';
import '../../../settings/notifier.dart';
import '../../components/motion.dart';
import '../../shared/theme/theme.dart';
import 'captions_view.dart';
import 'elsewhere_stage.dart';
import 'picture_view.dart';
import 'player_actions.dart';
import 'player_layout.dart';
import 'route_problem.dart';
import 'player_value.dart';
import 'stage_gestures.dart';
import 'torrent_stats.dart';

/// The picture and the captions drawn on it, or what stands for them when it
/// is on another device. In the full player, presses on
/// it are commands.
class PlayerPicture extends ConsumerWidget {
  const PlayerPicture({
    super.key,
    required this.actions,
    required this.full,
    required this.item,
  });

  final PlayerActions actions;
  final bool full;
  final PlaybackItem? item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ui = actions.ui, engine = actions.local?.engine;
    final style = ref.watch(
      settingsProvider.select((s) => s.streaming.subtitleStyle),
    );
    final video = engine == null
        ? ElsewhereStage(actions: actions, item: item, full: full)
        : PictureView(
            controller: engine.video,
            picture: engine.picture,
            plain: !full,
          );
    final layout = context.playerLayout;
    final stack = Stack(
      fit: StackFit.expand,
      children: [
        if (full) StageGestures(actions: actions, child: video) else video,
        if (engine != null)
          ListenableBuilder(
            listenable: Listenable.merge([ui, engine.subtitleRendering]),
            builder: (context, _) =>
                engine.subtitleRendering.output != SubtitleOutput.app
                ? const SizedBox.shrink()
                : CaptionsView(
                    player: engine.player,
                    captions: engine.streaming.subtitles,
                    lifted:
                        full && ui.controlsVisible && !layout.liftsPicture(ui),
                    clearance: ui.deckExtent,
                    compact: !full,
                    style: style,
                  ),
          ),
      ],
    );
    return ListenableBuilder(
      listenable: ui,
      child: stack,
      builder: (context, stack) => AnimatedPadding(
        duration: reduceMotion(context) ? Duration.zero : Motion.panel,
        curve: Motion.change,
        padding: EdgeInsets.only(
          bottom: full && layout.liftsPicture(ui)
              ? MediaQuery.sizeOf(context).height *
                    (1 - PlayerLayout.aboveSheet)
              : 0,
        ),
        // Artwork behind it reaches past its edges, onto a panel's side.
        child: ClipRect(child: stack),
      ),
    );
  }
}

/// Covers the picture with the title's artwork until its first frame.
class PlayerOpeningCover extends StatelessWidget {
  const PlayerOpeningCover({
    super.key,
    required this.engine,
    required this.session,
    required this.full,
  });

  final PlaybackEngine engine;
  final PlayerSession session;
  final bool full;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: engine.streaming.status,
    builder: (context, stream, _) => PlayerValue(
      stream: engine.player.stream.width,
      initial: engine.player.state.width,
      builder: (context, width) => AnimatedSwitcher(
        duration: const Duration(milliseconds: 450),
        child:
            (width == null ||
                    width <= 0 ||
                    stream?.stage != StreamStage.streaming) &&
                stream?.stage != StreamStage.failed
            ? IgnorePointer(
                child: StreamOpeningCover(
                  stream: stream,
                  subject: session.current?.title ?? session.request.subject,
                  label: !full
                      ? ''
                      : session.queue == null && session.error == null
                      ? _resolvingLabel(session.request)
                      : streamLabel(stream),
                ),
              )
            : const SizedBox.shrink(),
      ),
    ),
  );

  static String _resolvingLabel(PlayRequest request) => switch (request) {
    PlayTitle(:final title) => 'Finding the first episode of ${title.title}',
    PlayEpisode() => 'Starting ${request.subject.title}',
  };
}
