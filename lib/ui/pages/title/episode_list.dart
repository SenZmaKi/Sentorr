import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../imdb/models.dart';
import '../../../titles/episodes.dart';
import '../../components/buttons.dart';
import '../../components/cards/episode_row_skeleton.dart';
import '../../components/link_destination.dart';
import '../../components/load_error.dart';
import '../../shared/theme/theme.dart';
import '../../shared/title_format.dart';
import 'row_columns.dart';
import 'season_episode_row.dart';

class EpisodeList extends ConsumerWidget {
  const EpisodeList({
    super.key,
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
              message:
                  "Couldn't load ${seasonLabel(season).toLowerCase()}. "
                  'Check your connection.',
              onRetry: notifier.retry,
            )
          : Padding(
              padding: const EdgeInsets.symmetric(vertical: Space.s12),
              child: Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: Space.s12,
                runSpacing: Space.s8,
                children: [
                  Text(
                    'No episodes are listed for '
                    '${seasonLabel(season).toLowerCase()} yet.',
                    style: context.type.bodySmall.copyWith(
                      color: context.colors.foregroundSecondary,
                    ),
                  ),
                  SButton(
                    label: 'Check again',
                    icon: Icons.refresh,
                    onPressed: notifier.reload,
                  ),
                ],
              ),
            );
    }
    return RowColumns(
      rows: (compact) => [
        for (final e in state.items)
          if (e.title.id == episodeId)
            LinkDestination(
              key: ValueKey('episode-destination-${e.title.id}'),
              child: _row(e, compact),
            )
          else
            _row(e, compact),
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

  Widget _row(ImdbEpisode episode, bool compact) => SeasonEpisodeRow(
    key: ValueKey(episode.title.id),
    series: series,
    season: season,
    episode: episode,
    compact: compact,
  );
}
