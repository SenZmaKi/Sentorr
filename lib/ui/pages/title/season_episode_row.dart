import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../imdb/models.dart';
import '../../../library/models.dart';
import '../../../library/notifier.dart';
import '../../../lists/mark_watched.dart';
import '../../../player/models.dart';
import '../../../titles/airing.dart';
import '../../../titles/pick_up.dart';
import '../../components/cards/card_parts.dart';
import '../../components/cards/episode_row.dart';
import '../../components/cards/title_preview.dart';
import '../../components/download_button.dart';
import '../../components/elsewhere_button.dart';
import '../../components/title_artwork.dart';
import '../../shared/play_route.dart';
import '../../shared/title_format.dart';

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
    // Torrents are searched for by number: without one, only a copy already
    // here can play.
    final unnumbered =
        episode.episodeNumber == null &&
        ref.watch(offlineStateProvider(e.id)) is NotDownloaded;
    final unavailable = upcoming || unnumbered;
    final VoidCallback? play = playing
        ? ref.returnToPlayer
        : unavailable
        ? null
        : () => ref.playEpisode(series, episode, season: season);
    final seen =
        episode.episodeNumber != null &&
        ref.watch(
          episodeSeenProvider((
            series.id,
            (
              season: episode.seasonNumber ?? season,
              episode: episode.episodeNumber!,
            ),
          )),
        );
    final started = ref.watch(partlyWatchedProvider(e.id));
    final still = e.poster != null
        ? TitleArtwork(image: e.poster)
        : TitleBackdrop(title: series);
    return EpisodeRow(
      code: code,
      name: e.title,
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
      artwork: still,
      semanticLabel: playing
          ? 'Back to player, $code, ${e.title}'
          : '${unavailable ? '' : 'Play '}$code, ${e.title}',
      onTap: play,
      trailing: unavailable ? null : DownloadButton(item: item),
      preview: (_) => EpisodePreview(
        series: series,
        episode: episode,
        season: season,
        artwork: still,
        onPlay: play,
        onOpen: play,
      ),
    );
  }
}
