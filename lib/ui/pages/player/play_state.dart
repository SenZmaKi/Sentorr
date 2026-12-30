import 'package:flutter/widgets.dart';

import '../../../player/engine.dart';

/// Rebuilds [builder] with whether a play button shows playback running,
/// including while media is still loading.
class PlayState extends StatelessWidget {
  const PlayState({super.key, required this.engine, required this.builder});

  final PlaybackEngine engine;
  final Widget Function(BuildContext context, bool playing) builder;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: engine.intent,
    builder: (context, _) => builder(context, engine.intent.playing),
  );
}
