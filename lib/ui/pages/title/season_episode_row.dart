import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../following/watch_marks.dart';
import '../../../imdb/models.dart';
import '../../../library/models.dart';
import '../../../library/notifier.dart';
import '../../../lists/completed_episodes.dart';
import '../../../lists/mark_watched.dart';
import '../../../player/models.dart';
import '../../../titles/airing.dart';
import '../../../titles/pick_up.dart';
import '../../components/cards/card_parts.dart';
import '../../components/cards/episode_row.dart';
import '../../components/cards/title_preview.dart';
import '../../components/download_button.dart';
import '../../components/elsewhere_control.dart';
import '../../components/title_artwork.dart';
import '../../shared/early_search.dart';
import '../../shared/layout/adaptive.dart';
import '../../shared/play_route.dart';
import '../../shared/title_format.dart';
import 'episode_watched_button.dart';

/// One episode of a season: how far the viewer is in it and where it is,
/// then when it aired and its rating.
class SeasonEpisodeRow extends ConsumerWidget {
  const SeasonEpisodeRow({
    super.key,
    required this.series,
    required this.season,
    required this.episode,
    required this.compact,
  });

  final ImdbTitle series;
  final int season;
  final ImdbEpisode episode;
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final e = episode.title;
    final item = PlaybackItem.episode(series, episode, season: season);
    final code = episodeCode(item.season, item.episode);
    final aired = episode.releaseDate?.dateTime;
    final upcoming = isUpcoming(episode);
    final playing = ref.watch(
      nowPlayingProvider.select((now) => now?.id == e.id),
    );
    final unnumbered = _unsearchable(ref, episode);
    final unavailable = ref.awaitsEpisode(episode) || unnumbered;
    final VoidCallback? play = playing
        ? ref.returnToPlayer
        : _play(ref, series, season, episode);
    final seen = ref.watch(
      episodeSeenProvider((
        series.id,
        episodeRef(episode, episode.seasonNumber ?? season),
      )),
    );
    final started = ref.watch(partlyWatchedProvider(e.id));
    return EpisodeRow(
      code: code,
      name: e.title,
      selectionId: e.id,
      compact: compact,
      selected: playing,
      // A narrow row cuts the end off, so what changes comes first.
      meta: [
        if (seen) const MetaItem('Watched', icon: Icons.check_rounded),
        if (started != null)
          MetaItem(
            '${stampLabel(started.remaining)} left',
            icon: Icons.timelapse_rounded,
          ),
        if (unnumbered && !upcoming)
          const MetaItem(
            "No episode number, so it can't be searched for",
            icon: Icons.search_off_rounded,
          ),
        ?elsewhereFact(ref, e.id),
        if (aired != null)
          MetaItem(
            upcoming ? 'Airs ${dateLabel(aired)}' : dateLabel(aired),
            icon: Icons.event_outlined,
          )
        else if (upcoming)
          MetaItem(
            'Expected ${partialDateLabel(episode.releaseDate)}',
            icon: Icons.event_outlined,
          ),
        if (e.rating != null)
          MetaItem(
            e.rating!.toStringAsFixed(1),
            icon: Icons.star_rounded,
            technical: true,
          ),
      ],
      plot: e.plot,
      duration: e.runtimeSeconds == null
          ? null
          : stampLabel(Duration(seconds: e.runtimeSeconds!)),
      artwork: _still(series, episode),
      semanticLabel: playing
          ? 'Back to player, $code, ${e.title}'
          : '${unavailable ? '' : 'Play '}$code, ${e.title}',
      onTap: play,
      trailing: unavailable
          ? null
          : context.input == InputMode.remote
          // Without a pointer's preview to offer it.
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                EpisodeWatchedButton(
                  series: series,
                  episode: refOf(item),
                  seen: seen,
                ),
                DownloadButton(item: item),
              ],
            )
          : DownloadButton(item: item),
      preview: (_) =>
          SeasonEpisodeCard(series: series, season: season, episode: episode),
    );
  }
}

/// An episode's card on its series' page, over its row or in a sheet.
class SeasonEpisodeCard extends ConsumerWidget {
  const SeasonEpisodeCard({
    super.key,
    required this.series,
    required this.season,
    required this.episode,
  });

  final ImdbTitle series;
  final int season;
  final ImdbEpisode episode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final play = _play(ref, series, season, episode);
    return EpisodePreview(
      series: series,
      episode: episode,
      season: season,
      artwork: _still(series, episode),
      onPlay: play,
      onOpen: play,
    );
  }
}

Widget _still(ImdbTitle series, ImdbEpisode episode) =>
    episode.title.poster != null
    ? TitleArtwork(image: episode.title.poster)
    : TitleBackdrop(title: series);

/// Torrents are searched for by number: without one, only a copy already
/// here can play.
bool _unsearchable(WidgetRef ref, ImdbEpisode episode) =>
    episode.episodeNumber == null &&
    ref.watch(offlineStateProvider(episode.title.id)) is NotDownloaded;

/// Plays [episode], or returns to it in the player; null while there is
/// nothing to play.
VoidCallback? _play(
  WidgetRef ref,
  ImdbTitle series,
  int season,
  ImdbEpisode episode,
) => ref.awaitsEpisode(episode) || _unsearchable(ref, episode)
    ? null
    : () => ref.playEpisode(series, episode, season: season);
