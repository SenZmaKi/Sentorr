import 'package:flutter/material.dart';

import '../../../imdb/models.dart';
import '../../components/selection/selection_item.dart';
import '../../components/skeleton.dart';
import '../../shared/theme/theme.dart';
import 'season_download_button.dart';
import 'season_watched_button.dart';

/// Selects episodes, or marks or downloads the whole season; a skeleton before any of its
/// episodes are known.
class SeasonActions extends StatelessWidget {
  const SeasonActions({
    super.key,
    required this.series,
    required this.season,
    required this.lastAired,
    required this.loading,
  });

  final ImdbTitle series;
  final int season;
  final int lastAired;
  final bool loading;

  @override
  Widget build(BuildContext context) => !loading
      ? Row(
          mainAxisSize: MainAxisSize.min,
          spacing: Space.s4,
          children: [
            const SelectButton(),
            if (lastAired > 0) ...[
              SeasonWatchedButton(
                series: series,
                season: season,
                lastAired: lastAired,
              ),
              SeasonDownloadButton(series: series, season: season),
            ],
          ],
        )
      : SizedBox(
          width: context.density.iconButton * 3 + Space.s4 * 2,
          height: context.density.iconButton,
          child: const Padding(
            padding: EdgeInsets.all(Space.s8),
            child: Skeleton(radius: Radii.control),
          ),
        );
}
