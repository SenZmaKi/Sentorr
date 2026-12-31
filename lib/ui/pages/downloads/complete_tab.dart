import 'package:flutter/material.dart';

import '../../../sync/elsewhere.dart';
import '../../shared/theme/theme.dart';
import '../../shared/title_format.dart';
import 'complete_headings.dart';
import 'download_groups.dart';
import 'downloads_focus.dart';
import 'elsewhere_section.dart';

/// Downloads on this device: movies first, then each collection and series
/// under its name, a season's episodes together in order.
class CompleteTab extends StatelessWidget {
  const CompleteTab({
    super.key,
    required this.views,
    this.collections = const {},
    this.elsewhere = const [],
    required this.compact,
  });

  final List<DownloadView> views;
  final DownloadCollections collections;

  /// Paired devices' finished downloads that this device lacks.
  final List<DeviceHoldings> elsewhere;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final places = FocusPlaces();
    if (views.isEmpty) {
      if (elsewhere.any((d) => d.items.isNotEmpty)) {
        final first = places.take(ElsewhereSection.count(elsewhere));
        return DownloadsColumn(
          places: places,
          children: [
            ElsewhereSection(
              elsewhere,
              place: first,
              compact: compact,
              first: true,
            ),
          ],
        );
      }
      return const DownloadsEmpty(
        icon: Icons.download_done_rounded,
        title: 'Nothing downloaded yet',
        message:
            'Finished downloads appear here and play without waiting for '
            'peers.',
      );
    }
    final c = context.colors;
    return DownloadsColumn(
      places: places,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.s12),
          child: Text(
            '${sizeLabel(totalBytes(views))} · plays without waiting for '
            'peers',
            style: context.type.bodySmall.copyWith(color: c.foregroundMuted),
          ),
        ),
        for (final (name, group) in seriesGroups(views, collections)) ...[
          const SizedBox(height: Space.s24),
          if (name != null)
            places.place(
              ('heading', group.first.entry.item.series?.id ?? name),
              CompleteHeading(
                name,
                group,
                collection: collections[group.first.entry.id],
              ),
            ),
          for (final season in seasonGroups(group, collections)) ...[
            if (season.first.entry.item.isEpisode)
              places.place((
                'season',
                groupKey(season, collections),
              ), CompleteSeasonHeading(season))
            else
              const SizedBox(height: Space.s8),
            DownloadRows(
              season,
              key: groupKey(season, collections),
              first: places.take(season.length),
              compact: compact,
            ),
          ],
        ],
        ElsewhereSection(
          elsewhere,
          place: places.take(ElsewhereSection.count(elsewhere)),
          compact: compact,
        ),
      ],
    );
  }
}
