import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../imdb/models.dart';
import '../../../library/season_offline.dart';
import '../../components/title_link.dart';
import '../../shared/download_actions.dart';
import '../../shared/theme/theme.dart';
import '../../shared/title_route.dart';
import 'group_header.dart';

/// Heads a season's episodes on the Downloads page.
class SeasonHeader extends ConsumerWidget {
  const SeasonHeader({
    super.key,
    required this.series,
    required this.season,
    this.showSeries = true,
  });

  final ImdbTitle series;
  final int season;

  /// False under a heading that already names the series.
  final bool showSeries;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final key = (series.id, season);
    final group = ref.watch(seasonOfflineProvider(key));
    return GroupHeader(
      title: TitleLink(
        title: series,
        season: season,
        section: TitleSection.episodes,
        child: Text(
          showSeries ? '${series.title} · Season $season' : 'Season $season',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: context.type.label.copyWith(color: context.colors.foreground),
        ),
      ),
      group: group,
      noun: 'season',
      item: 'episode',
      onPause: (pause) => ref.pauseSeason(key, group.downloadIds, pause),
      onCancel: () => ref.cancelSeason(context, key, group.downloadIds),
    );
  }
}
