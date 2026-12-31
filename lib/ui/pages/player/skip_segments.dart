import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../player/playback_controls.dart';
import '../../../skip/models.dart';
import '../../../skip/provider.dart';

/// Rebuilds with the intro and credits found, and whether they can be trusted
/// for what is open. Finding them takes the file, so there are none when the
/// picture is on another device.
class SkipSegments extends ConsumerWidget {
  const SkipSegments({
    super.key,
    required this.controls,
    required this.builder,
  });

  final PlaybackControls controls;
  final Widget Function(
    BuildContext context,
    EpisodeSegments segments,
    bool ready,
  )
  builder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (controls.local == null) {
      return builder(context, const EpisodeSegments(), false);
    }
    final detection = ref.watch(skipDetectionProvider);
    return ValueListenableBuilder(
      valueListenable: detection.segments,
      builder: (context, segments, _) =>
          builder(context, segments, detection.ready),
    );
  }
}
