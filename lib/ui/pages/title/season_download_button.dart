import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../imdb/models.dart';
import '../../../library/download_place.dart';
import '../../../library/models.dart';
import '../../../library/notifier.dart';
import '../../../library/season_offline.dart';
import '../../../titles/airing.dart';
import '../../../titles/episodes.dart';
import '../../components/group_download_button.dart';
import '../../shared/download_actions.dart';
import '../../shared/group_deletion.dart';

/// Downloads the shown season, from the end of the season chips.
class SeasonDownloadButton extends ConsumerWidget {
  const SeasonDownloadButton({
    super.key,
    required this.series,
    required this.season,
    this.iconOnly = false,
  });

  final ImdbTitle series;
  final int season;
  final bool iconOnly;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final key = (series.id, season);
    final group = ref.watch(seasonOfflineProvider(key));
    return GroupDownloadButton(
      group: group,
      complete: ref.watch(
        _completeProvider((season: key, ended: allAired(series))),
      ),
      iconOnly: iconOnly,
      noun: 'season',
      name: 'season $season',
      place: DownloadedSeason(series.id, season),
      onDownload: () => ref.downloadSeason(context, series, season),
      onPause: (pause) => ref.pauseSeason(key, group.downloadIds, pause),
      onCancel: () => ref.cancelSeason(context, key, group.downloadIds),
      onDelete: () => ref.deleteSeason(context, key, name: series.title),
    );
  }
}

/// Every aired episode of the season is on this device, as far as the
/// loaded pages tell; unknown while more pages remain.
final _completeProvider = Provider.autoDispose
    .family<bool, ({SeasonKey season, bool ended})>((ref, key) {
      final episodes = ref.watch(seasonEpisodesProvider(key.season));
      if (episodes.loading || episodes.hasMore) return false;
      final aired = {
        for (final e in airedEpisodesOf(episodes.items, all: key.ended))
          if (e.episodeNumber != null) e.title.id,
      };
      if (aired.isEmpty) return false;
      final states = {
        for (final id in aired) id: ref.watch(offlineStateProvider(id)),
      };
      return states.values.every((s) => s is Downloaded);
    });
