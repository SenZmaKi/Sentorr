import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../following/models.dart';
import '../../../imdb/models.dart';
import '../../../lists/mark_watched.dart';
import '../../components/group_watched_button.dart';

/// Marks a season watched or clears its watched status.
class SeasonWatchedButton extends ConsumerWidget {
  const SeasonWatchedButton({
    super.key,
    required this.series,
    required this.season,
    required this.aired,
  });

  final ImdbTitle series;
  final int season;

  /// The season's episodes that are out; never empty.
  final List<EpisodeRef> aired;

  @override
  Widget build(BuildContext context, WidgetRef ref) => GroupWatchedButton(
    name: 'season $season',
    seen: aired.every((e) => ref.watch(episodeSeenProvider((series.id, e)))),
    clearing: 'Its episodes are no longer marked as seen.',
    onMark: (watched) {
      final marker = ref.read(watchedMarkerProvider);
      return watched
          ? marker.markSeason(series, season)
          : marker.unmarkSeason(series, season);
    },
  );
}
