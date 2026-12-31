import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../following/models.dart';
import '../../../imdb/models.dart';
import '../../../lists/mark_watched.dart';
import '../../components/buttons.dart';
import '../../shared/download_removal.dart' show reported;

/// Marks one episode watched, or clears it.
class EpisodeWatchedButton extends ConsumerWidget {
  const EpisodeWatchedButton({
    super.key,
    required this.series,
    required this.episode,
    required this.seen,
  });

  final ImdbTitle series;
  final EpisodeRef episode;
  final bool seen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = seen ? 'unwatched' : 'watched';
    return SIconButton(
      icon: seen ? Icons.remove_done_rounded : Icons.done_rounded,
      tooltip: 'Mark $state',
      onPressed: () {
        final marker = ref.read(watchedMarkerProvider);
        unawaited(
          reported(
            "Couldn't mark ${series.title} $state",
            () => seen
                ? marker.unmark(series, [episode])
                : marker.mark(series, [episode]),
          ),
        );
      },
    );
  }
}
