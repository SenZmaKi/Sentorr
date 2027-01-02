import 'dart:async';

import 'package:flutter/material.dart';

import '../../../player/subtitle_rendering.dart';
import 'local_actions.dart';
import 'menu_rows.dart';

/// Says why the chosen picture subtitles do not show, and offers the video
/// output that can show them. The viewer decides, as some televisions corrupt
/// video on it.
class PictureSubtitlesNotice extends StatelessWidget {
  const PictureSubtitlesNotice({super.key, required this.actions});

  final LocalPlayerActions actions;

  @override
  Widget build(BuildContext context) {
    final rendering = actions.engine.subtitleRendering;
    return ListenableBuilder(
      listenable: rendering,
      builder: (context, _) => rendering.output != SubtitleOutput.unavailable
          ? const SizedBox.shrink()
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const PlayerMenuNote(
                  'These subtitles are pictures, which Direct surface cannot '
                  'show. They need the GPU renderer.',
                ),
                PlayerMenuRow(
                  icon: Icons.memory_outlined,
                  label: 'Use GPU for this video',
                  onTap: () => unawaited(actions.useGpuForSubtitles()),
                ),
              ],
            ),
    );
  }
}
