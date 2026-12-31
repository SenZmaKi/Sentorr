import 'package:flutter/material.dart';

import '../../../../settings/models.dart';
import '../settings_controls.dart';
import '../settings_group.dart';
import 'playback_detection_tile.dart';
import 'streaming_scope.dart';
import 'video_formats_tile.dart';

/// How videos are decoded and drawn, for all of them or by format.
class VideoCompatibilityGroup extends StatelessWidget {
  const VideoCompatibilityGroup({
    super.key,
    required this.settings,
    required this.edit,
  });

  final StreamingSettings settings;
  final StreamingEdit edit;

  @override
  Widget build(BuildContext context) {
    final s = settings;
    final video = s.videoCompatibility.normalized();
    final renderers = VideoCompatibility.renderers();
    return SettingsGroup(
      title: 'Video compatibility',
      keywords:
          'playback decoding rendering graphics GPU hardware acceleration',
      description: 'How this device decodes and displays video, unless a format has its own settings',
      children: [
        SettingsTile(
          icon: Icons.memory_rounded,
          title: 'Video decoder',
          subtitle: 'Auto falls back to software for videos the hardware can\'t decode. Hardware copy can help with compatibility. Software uses the CPU',
          keywords:
              'hardware acceleration mediacodec codec cpu gpu graphics '
              'copy software black screen stutter',
          trailing: ChoiceField<VideoDecoderMode>(
            value: video.decoder,
            options: VideoCompatibility.decoders(),
            width: 208,
            labelOf: (mode) => autoLabel(
              mode.label,
              mode == VideoDecoderMode.auto,
              video
                  .copyWith(decoder: VideoDecoderMode.auto)
                  .resolve()
                  .decoder()
                  .label,
            ),
            semanticLabel: 'Video decoder',
            onChanged: (mode) => edit(
              (s) => s.copyWith(
                videoCompatibility: s.videoCompatibility.normalized().copyWith(
                  decoder: mode,
                ),
              ),
            ),
          ),
        ),
        if (renderers.length > 1)
          SettingsTile(
            icon: Icons.monitor_rounded,
            title: 'Video renderer',
            subtitle: video.resolve().isDirect
                ? 'Direct surface bypasses GPU video rendering, except for videos that need it. Screenshots and frame-based credits detection are unavailable'
                : 'Direct surface can help with video corruption on some TVs',
            keywords:
                'surface gpu rendering Android TV green black screen stripes '
                'corruption',
            trailing: ChoiceField<VideoRendererMode>(
              value: video.renderer,
              options: renderers,
              width: 208,
              labelOf: (mode) => autoLabel(
                mode.label,
                mode == VideoRendererMode.auto,
                video
                    .copyWith(renderer: VideoRendererMode.auto)
                    .resolve()
                    .renderer
                    .label,
              ),
              semanticLabel: 'Video renderer',
              onChanged: (mode) => edit(
                (s) => s.copyWith(
                  videoCompatibility: s.videoCompatibility
                      .normalized()
                      .copyWith(renderer: mode),
                ),
              ),
            ),
          ),
        const VideoFormatsTile(),
        const PlaybackDetectionTile(),
      ],
    );
  }
}
