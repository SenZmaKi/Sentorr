import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../library/models.dart';
import '../../../library/notifier.dart';
import '../../../player/models.dart';
import '../../components/cards/card_parts.dart';
import '../../components/cards/episode_row.dart';
import '../../components/download_button.dart';
import '../../components/link_destination.dart';
import '../../components/section_header.dart';
import '../../components/title_artwork.dart';
import '../../shared/play_route.dart';
import '../../shared/theme/theme.dart';
import '../../shared/title_format.dart';
import 'row_columns.dart';

/// The downloaded episodes of a series, in air order.
final downloadedEpisodesProvider = Provider.autoDispose
    .family<List<PlaybackItem>, String>((ref, seriesId) {
      final all = ref.watch(libraryProvider);
      return [
        for (final e in all)
          if (e.item.series?.id == seriesId &&
              ref.watch(offlineStateProvider(e.id)) is Downloaded)
            e.item,
      ]..sort((a, b) {
        final season = (a.season ?? 0).compareTo(b.season ?? 0);
        return season != 0
            ? season
            : (a.episode ?? 0).compareTo(b.episode ?? 0);
      });
    });

/// What can still be watched of a series while IMDb's listing of it cannot
/// be reached.
class DownloadedEpisodes extends ConsumerWidget {
  const DownloadedEpisodes({super.key, required this.episodes, this.episodeId});

  final List<PlaybackItem> episodes;

  /// The one a link leads to.
  final String? episodeId;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SectionHeader(
        icon: Icons.download_done_rounded,
        title: 'Downloaded episodes',
        subtitle: "The full list isn't available right now",
        count: '${episodes.length}',
      ),
      const SizedBox(height: Space.s12),
      RowColumns(
        ids: [for (final item in episodes) item.id],
        entry: episodeId,
        rows: (compact) => [
          for (final item in episodes)
            LinkDestination(
              key: ValueKey(item.id),
              request: item.id == episodeId ? episodeId : null,
              child: EpisodeRow(
                code: episodeCode(item.season, item.episode),
                name: item.title.title,
                compact: compact,
                selected: ref.watch(
                  nowPlayingProvider.select((now) => now?.id == item.id),
                ),
                meta: const [
                  MetaItem('Downloaded', icon: Icons.download_done_rounded),
                ],
                plot: item.title.plot,
                artwork: item.title.poster != null
                    ? TitleArtwork(image: item.title.poster)
                    : TitleBackdrop(title: item.series!),
                semanticLabel:
                    'Play ${episodeCode(item.season, item.episode)}, '
                    '${item.title.title}',
                onTap: () => ref.playItem(item),
                trailing: DownloadButton(item: item),
              ),
            ),
        ],
      ),
    ],
  );
}
