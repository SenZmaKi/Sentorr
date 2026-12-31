import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';

import '../../../skip/models.dart';
import '../../../skip/provider.dart';
import 'downloaded_track.dart';
import 'player_actions.dart';
import 'remote_scope.dart';
import 'player_ui.dart';
import 'player_value.dart';
import 'seek_bar.dart';
import 'seek_track.dart';

/// The seek bar with downloaded spans, previews and detected chapters.
class Scrubber extends ConsumerWidget {
  const Scrubber({
    required this.player,
    required this.actions,
    required this.ui,
  });

  final Player player;
  final PlayerActions actions;
  final PlayerUi ui;

  static String _label(SegmentKind kind) => switch (kind) {
    SegmentKind.intro => 'Intro',
    SegmentKind.recap => 'Recap',
    SegmentKind.credits => 'Credits',
    SegmentKind.postCredits => 'After the credits',
  };

  /// Detected segments as named stretches of the timeline.
  static List<SeekChapter> _chapters(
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
    final s = player.stream;
    final remote = PlayerRemoteScope.maybeOf(context);
    final segments = ref.watch(skipDetectionProvider).segments;
    return DownloadedTrack(
      status: actions.engine.streaming.status,
      cached: actions.engine.cacheRanges,
      builder: (context, downloaded) => PlayerValue(
        stream: s.duration,
        initial: player.state.duration,
        builder: (context, duration) => PlayerValue(
          stream: s.position,
          initial: player.state.position,
          builder: (context, position) => ValueListenableBuilder(
            valueListenable: segments,
            builder: (context, found, _) => SeekBar(
              scrub: remote?.scrub,
              focusNode: remote?.focus.seekBar,
              previews: actions.engine.previews,
              position: position,
              duration: duration,
              downloaded: downloaded,
              chapters: _chapters(found, duration),
              onSeek: actions.engine.seek,
              seeking: () => actions.engine.buffering.value,
              onScrubbing: (on) => ui.hovering = on,
            ),
          ),
        ),
      ),
    );
  }
}
