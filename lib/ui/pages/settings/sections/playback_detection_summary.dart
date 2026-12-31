import 'package:flutter/material.dart';

import '../../../../player/compatibility_probe.dart';
import '../../../../settings/streaming_settings.dart';
import '../../../components/buttons.dart';
import '../../../shared/theme/theme.dart';

/// What the test settled on for each format, any of which can be tested
/// again on its own.
class PlaybackDetectionSummary extends StatelessWidget {
  const PlaybackDetectionSummary({
    super.key,
    required this.picked,
    required this.missed,
    required this.settings,
    required this.onRetest,
  });

  final Map<VideoFormat, CompatibilityResult> picked;

  /// Formats the last test found nothing for, which stay as they were.
  final Set<VideoFormat> missed;
  final StreamingSettings settings;
  final ValueChanged<CompatibilityClip> onRetest;

  static String _usedFor(VideoFormat format) => switch (format) {
    VideoFormat.h264 => 'Most movies and shows',
    VideoFormat.hevc => 'Smaller files, often 4K',
    VideoFormat.hevc10 => 'Most HDR and 4K releases',
    VideoFormat.av1 => 'Newer, smaller releases',
    VideoFormat.vp9 => 'Mostly web videos',
  };

  String _choice(VideoFormat format) {
    final result = picked[format];
    if (result == null) {
      return settings.videoCompatibilityFor(format).detailedLabel;
    }
    // Auto aims for hardware, which cannot decode every format.
    return result.config.decoder == VideoDecoderMode.auto && !result.hardware
        ? autoLabel(
            VideoDecoderMode.auto.label,
            true,
            VideoDecoderMode.software.label,
          )
        : result.config.detailedLabel;
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final clip in CompatibilityClip.values) _row(context, clip),
    ],
  );

  Widget _row(BuildContext context, CompatibilityClip clip) {
    final colors = context.colors;
    final format = clip.format;
    final kept = missed.contains(format);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Space.s4),
      child: Row(
        children: [
          Icon(
            kept ? Icons.info_outline_rounded : Icons.check_circle_rounded,
            size: IconSizes.control,
            color: kept ? colors.warning : colors.success,
            semanticLabel: kept ? 'Not changed' : 'Confirmed',
          ),
          const SizedBox(width: Space.s12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text.rich(
                  TextSpan(
                    text: format.label,
                    style: context.type.label.copyWith(
                      color: colors.foreground,
                    ),
                    children: [
                      TextSpan(
                        text: '  ${_usedFor(format)}',
                        style: context.type.caption.copyWith(
                          color: colors.foregroundMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                Text(
                  kept
                      ? 'Nothing confirmed, keeping ${_choice(format)}'
                      : _choice(format),
                  style: context.type.bodySmall.copyWith(
                    color: colors.foregroundSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: Space.s8),
          SButton.ghost(
            label: 'Test ${format.label} again',
            labelContent: const Text('Test again'),
            onPressed: () => onRetest(clip),
          ),
        ],
      ),
    );
  }
}
