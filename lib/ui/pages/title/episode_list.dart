import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../lists/mark_watched.dart';

import '../../../imdb/models.dart';
import '../../../titles/episodes.dart';
import '../../../player/models.dart';
import '../../components/buttons.dart';
import '../../components/download_button.dart';
import '../../components/elsewhere_button.dart';
import '../../components/cards/card_parts.dart';
import '../../components/cards/episode_row.dart';
import '../../components/cards/episode_row_skeleton.dart';
import '../../components/cards/title_preview.dart';
import '../../components/load_error.dart';
import '../../components/title_artwork.dart';
import '../../shared/theme/theme.dart';
import '../../shared/title_format.dart';
import '../../shared/play_route.dart';
import '../../components/link_destination.dart';
import 'row_columns.dart';

class EpisodeList extends ConsumerWidget {
  const EpisodeList({
    required this.series,
    required this.season,
    required this.state,
    this.episodeId,
  });

  final ImdbTitle series;
  final int season;
  final SeasonEpisodes state;
  final String? episodeId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notifier = ref.read(
      seasonEpisodesProvider((series.id, season)).notifier,
    );
    if (state.loading) return const EpisodeListSkeleton();
    if (state.items.isEmpty) {
      return state.error != null
          ? LoadError(
              message: "Couldn't load season $season. Check your connection.",
              onRetry: notifier.retry,
            )
          : Padding(
              padding: const EdgeInsets.symmetric(vertical: Space.s12),
              child: Text(
                'No episodes are listed for season $season yet.',
                style: context.type.bodySmall.copyWith(
                  color: context.colors.foregroundSecondary,
                ),
              ),
            );
    }
    return RowColumns(
      rows: (compact) => [
        for (final e in state.items)
          if (e.title.id == episodeId)
            LinkDestination(
              key: ValueKey('episode-destination-${e.title.id}'),
              child: _row(ref, e, compact: compact),
            )
          else
            _row(ref, e, compact: compact),
      ],
      footer: state.error != null
          ? LoadError(
              message: "Couldn't load more episodes.",
              onRetry: notifier.retry,
            )
          : state.hasMore
          ? Center(
              child: SButton(
                label: 'Show more episodes',
                icon: Icons.expand_more_rounded,
                loading: state.loadingMore,
                onPressed: notifier.loadMore,
              ),
            )
          : null,
    );
  }

  Widget _row(WidgetRef ref, ImdbEpisode episode, {required bool compact}) {
    final e = episode.title;
    final code = episodeCode(
      episode.seasonNumber ?? season,
      episode.episodeNumber,
    );
    final aired = episode.releaseDate?.dateTime;
    final upcoming = aired != null && aired.isAfter(DateTime.now());
    final VoidCallback? play = upcoming
        ? null
        : () => ref.playEpisode(series, episode, season: season);
    final still = e.poster != null
        ? TitleArtwork(image: e.poster)
        : TitleBackdrop(title: series);
    return Consumer(
      builder: (context, ref, _) => EpisodeRow(
        code: code,
        name: e.title,
        selectionId: e.id,
        compact: compact,
        meta: [
          if (aired != null)
            MetaItem(
              upcoming ? 'Airs ${dateLabel(aired)}' : dateLabel(aired),
              icon: Icons.event_outlined,
            ),
          if (e.rating != null)
            MetaItem(
              e.rating!.toStringAsFixed(1),
              icon: Icons.star_rounded,
              technical: true,
            ),
          ?elsewhereFact(ref, e.id),
          if (episode.episodeNumber case final n?
              when ref.watch(
                episodeSeenProvider((
                  series.id,
                  (season: episode.seasonNumber ?? season, episode: n),
                )),
              ))
            const MetaItem('Watched', icon: Icons.check_rounded),
        ],
        plot: e.plot,
        duration: e.runtimeSeconds == null
            ? null
            : stampLabel(Duration(seconds: e.runtimeSeconds!)),
        artwork: still,
        semanticLabel: 'Play $code, ${e.title}',
        onTap: play,
        trailing: upcoming
            ? null
            : DownloadButton(
                item: PlaybackItem.episode(series, episode, season: season),
              ),
        preview: (_) => episodeCard(ref, series, episode, season),
      ),
    );
  }
}

/// [episode]'s card, shown over its row or in a sheet.
Widget episodeCard(
  WidgetRef ref,
  ImdbTitle series,
  ImdbEpisode episode,
  int season,
) {
  final aired = episode.releaseDate?.dateTime;
  final VoidCallback? play = aired != null && aired.isAfter(DateTime.now())
      ? null
      : () => ref.playEpisode(series, episode, season: season);
  return EpisodePreview(
    series: series,
    episode: episode,
    artwork: episode.title.poster != null
        ? TitleArtwork(image: episode.title.poster)
        : TitleBackdrop(title: series),
    onPlay: play,
    // Upcoming episodes have nothing to open; the card stays inert.
    onOpen: play ?? () {},
  );
}
