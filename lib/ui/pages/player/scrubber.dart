import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../skip/models.dart';
import 'player_actions.dart';
import 'remote_scope.dart';
import 'player_ui.dart';
import 'seek_bar.dart';
import 'seek_track.dart';
import 'skip_segments.dart';

/// The seek bar with downloaded spans, previews and detected chapters.
class Scrubber extends ConsumerWidget {
  const Scrubber({required this.actions, required this.ui, this.lift = 0});

  /// As [SeekBar.lift].
  final double lift;

  final PlayerActions actions;
  final PlayerUi ui;

  static String _label(SegmentKind kind) => switch (kind) {
    SegmentKind.intro => 'Intro',
    SegmentKind.recap => 'Recap',
    SegmentKind.credits => 'Credits',
    SegmentKind.postCredits => 'After the credits',
  };

  /// Detected segments as named stretches of the timeline.
  static List<SeekChapter> chapters(
    EpisodeSegments segments,
    Duration duration,
  ) {
    final total = duration.inMilliseconds;
    if (total <= 0) return const [];
    return [
      for (final s in segments.all)
        (
          start: s.start.inMilliseconds / total,
          end: (s.end ?? duration).inMilliseconds / total,
          label: _label(s.kind),
        ),
    ];
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controls = actions.controls;
    final remote = PlayerRemoteScope.maybeOf(context);
    return ValueListenableBuilder(
      valueListenable: controls.buffered,
      builder: (context, downloaded, _) => ValueListenableBuilder(
        valueListenable: controls.duration,
        builder: (context, duration, _) => ValueListenableBuilder(
          valueListenable: controls.position,
          builder: (context, position, _) => SkipSegments(
            controls: controls,
            builder: (context, found, _) => SeekBar(
              scrub: remote?.scrub,
              focusNode: remote?.focus.seekBar,
              previews: actions.local?.previews,
              position: position,
              duration: duration,
              downloaded: downloaded,
              chapters: Scrubber.chapters(found, duration),
              lift: lift,
              onSeek: controls.seek,
              seeking: () => controls.buffering.value,
              onScrubbing: (on) => ui.hovering = on,
            ),
          ),
        ),
      ),
    );
  }
}
