import 'package:flutter/material.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../../../components/buttons.dart';
import '../../../shared/theme/theme.dart';

/// The test video, offering [onReplay] over its last frame when given.
class PlaybackDetectionVideo extends StatelessWidget {
  const PlaybackDetectionVideo({super.key, this.video, this.onReplay});

  final VideoController? video;
  final VoidCallback? onReplay;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerLeft,
    child: ConstrainedBox(
      // Leaves room for the examples on a TV.
      constraints: BoxConstraints(
        maxWidth: MediaQuery.sizeOf(context).height < 640
            ? 360
            : double.infinity,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(Radii.control),
        child: AspectRatio(
          aspectRatio: 1920 / 804,
          child: Stack(
            fit: StackFit.expand,
            children: [
              const ColoredBox(color: Colors.black),
              if (video case final video?)
                Video(
                  key: ObjectKey(video),
                  controller: video,
                  controls: NoVideoControls,
                  subtitleViewConfiguration: const SubtitleViewConfiguration(
                    visible: false,
                  ),
                ),
              if (onReplay != null)
                Positioned(
                  right: Space.s8,
                  bottom: Space.s8,
                  child: SButton(
                    label: 'Watch again',
                    icon: Icons.replay_rounded,
                    onPressed: onReplay,
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}
