import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:sentorr/player/local_controls.dart';
import 'package:sentorr/player/session.dart';

/// The player's video without its page, whose animations a hidden window does
/// not draw. Shown windows run the whole app.
class LabPlayback extends ConsumerWidget {
  const LabPlayback({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final open = ref.watch(playerSessionProvider.select((s) => s != null));
    if (!open) return const SizedBox.shrink();
    final engine = ref.watch(localControlsProvider).local!.engine;
    return MaterialApp(
      home: Video(
        key: ObjectKey(engine),
        controller: engine.video,
        controls: NoVideoControls,
      ),
    );
  }
}
