import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../downloads/background_protection.dart';
import '../../../following/auto_downloads.dart';
import '../../../imdb/models.dart';
import '../../../library/download_place.dart';
import '../../../sync/elsewhere.dart';
import '../../../titles/episodes.dart';
import '../../shared/theme/theme.dart';
import 'collection_header.dart';
import 'download_destination.dart';
import 'download_groups.dart';
import 'downloads_focus.dart';
import 'elsewhere_section.dart';
import 'pending_rows.dart';
import 'review_section.dart';
import 'route_notice.dart';
import 'season_header.dart';

/// Downloads on their way: episodes waiting on a choice, seasons whose
/// torrents are being found, then transfers grouped by season or collection.
class OngoingTab extends ConsumerWidget {
  const OngoingTab({
    super.key,
    required this.views,
    required this.planning,
    this.pending = 0,
    required this.seasons,
    this.collections = const {},
    this.elsewhere = const [],
    required this.compact,
  });

  final List<DownloadView> views;
  final DownloadCollections collections;

  /// Items whose torrents are being found, not yet listed.
  final int planning;

  /// Downloads asked for but not queued, and copies that failed.
  final int pending;

  /// Seasons being found or queued, with their series.
  final Map<SeasonKey, ImdbTitle> seasons;

  /// Paired devices' downloads under way that this device lacks.
  final List<DeviceHoldings> elsewhere;
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reviews = ref.watch(autoDownloadReviewsProvider).length;
    final local =
        views.isNotEmpty ||
        planning > 0 ||
        pending > 0 ||
        seasons.isNotEmpty ||
        reviews > 0;
    final places = FocusPlaces();
    if (!local) {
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
        icon: Icons.downloading_rounded,
        title: 'Nothing downloading',
        message:
            'Download movies and episodes from their pages to watch without '
            'waiting for the torrent. Series you are watching can download '
            'new episodes as they air.',
      );
    }
    final c = context.colors;
    return DownloadsColumn(
      places: places,
      children: [
        const RouteNotice(),
        ReviewSection(first: places.take(ReviewSection.places(reviews))),
        if (views.isNotEmpty || planning > 0 || seasons.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.s12),
            child: Text(
              ref.watch(backgroundProtectionProvider) ??
                  (planning == 0
                      ? 'Downloads continue while Sentorr is open'
                      : 'Finding torrents for $planning more'),
              style: context.type.bodySmall.copyWith(color: c.foregroundMuted),
            ),
          ),
        if (pending > 0) ...[
          const SizedBox(height: Space.s8),
          PendingRows(first: places.take(pending), compact: compact),
        ],
        for (final MapEntry(key: (_, season), value: series) in seasons.entries)
          if (!views.any(
            (v) =>
                v.entry.item.series?.id == series.id &&
                v.entry.item.season == season,
          ))
            places.place(
              'header-${series.id}:$season',
              DownloadDestination(
                isAt: (place) =>
                    place is DownloadedSeason &&
                    place.seriesId == series.id &&
                    place.season == season,
                child: SeasonHeader(series: series, season: season),
              ),
            ),
        for (final group in seasonGroups(views, collections)) ...[
          if (group.first.entry.item.series case final series?)
            places.place(
              'header-${series.id}:${group.first.entry.item.season}',
              SeasonHeader(
                series: series,
                season: group.first.entry.item.season!,
              ),
            )
          else if (collections[group.first.entry.id] case final collection?)
            places.place(
              'header-collection:${collection.id}',
              CollectionHeader(
                id: collection.id,
                name: collection.name,
                first: collection.items.first.entry.item.title,
                movies: {for (final v in collection.items) v.entry.id},
              ),
            )
          else
            const SizedBox(height: Space.s8),
          DownloadRows(
            group,
            key: groupKey(group, collections),
            first: places.take(group.length),
            compact: compact,
          ),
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
