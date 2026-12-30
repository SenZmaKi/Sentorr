import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../imdb/models.dart';
import '../../../lists/mark_watched.dart';
import '../../components/group_watched_button.dart';

/// Marks a season watched or clears its watched status.
class SeasonWatchedButton extends ConsumerWidget {
  const SeasonWatchedButton({
    super.key,
    required this.series,
    required this.season,
    required this.lastAired,
  });

  final ImdbTitle series;
  final int season;

  /// The season's latest aired episode number.
  final int lastAired;

  @override
  Widget build(BuildContext context, WidgetRef ref) => GroupWatchedButton(
    name: 'season $season',
    seen: ref.watch(
      episodeSeenProvider((series.id, (season: season, episode: lastAired))),
    ),
    clearing: 'Its episodes are no longer marked as seen.',
    onMark: (watched) {
      final marker = ref.read(seasonMarkerProvider);
      return watched
          ? marker.mark(series, season)
          : marker.unmark(series, season);
    },
  );
}
