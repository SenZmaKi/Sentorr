import 'package:flutter/widgets.dart';

import '../../../../player/playback_controls.dart';

/// Rebuilds with the open file's tracks and those chosen from them.
class TrackState extends StatelessWidget {
  const TrackState({super.key, required this.controls, required this.builder});

  final PlaybackControls controls;
  final Widget Function(BuildContext context, PlaybackTracks tracks) builder;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: controls.tracks,
    builder: (context, tracks, _) => builder(context, tracks),
  );
}
