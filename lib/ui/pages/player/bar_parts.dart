import 'package:flutter/material.dart';

import '../../../player/models.dart';
import '../../components/motion.dart';
import '../../components/player_control.dart';
import '../../shared/theme/theme.dart';
import '../../shared/title_format.dart';

/// "S1 E4 · Name" for episodes, the title for movies.
String itemLabel(PlaybackItem item) => item.isEpisode
    ? '${episodeCode(item.season, item.episode)} · ${item.name}'
    : item.name;

/// Morphs between play and pause rather than swapping glyphs.
class PlayPauseGlyph extends StatefulWidget {
  const PlayPauseGlyph({required this.playing, this.color});

  final bool playing;
  final Color? color;

  @override
  State<PlayPauseGlyph> createState() => PlayPauseGlyphState();
}

class PlayPauseGlyphState extends State<PlayPauseGlyph>
    with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: Motion.panel,
    value: widget.playing ? 1 : 0,
  );

  @override
  void didUpdateWidget(PlayPauseGlyph oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.playing == widget.playing) return;
    final target = widget.playing ? 1.0 : 0.0;
    reduceMotion(context) ? _c.value = target : _c.animateTo(target);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedIcon(
    icon: AnimatedIcons.play_pause,
    progress: CurvedAnimation(parent: _c, curve: Motion.change),
    size: PlayerIconSize.of(context),
    color: widget.color ?? context.player.foreground,
  );
}
