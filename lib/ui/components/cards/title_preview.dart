import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../imdb/models.dart';
import '../../../imdb/providers.dart';
import '../../shared/early_search.dart';
import '../../shared/play_route.dart';
import '../../shared/title_format.dart';
import '../../shared/title_icons.dart';
import '../../../player/models.dart';
import '../../../titles/pick_up.dart';
import '../upcoming_button.dart';
import '../download_button.dart';
import '../list_badge.dart';
import '../list_button.dart';
import '../title_artwork.dart';
import 'card_parts.dart';
import 'preview_card.dart';

/// Hover preview for an IMDb title. Hovering also warms the title page,
/// since both read the same details.
class TitlePreview extends ConsumerWidget {
  const TitlePreview({
    super.key,
    required this.title,
    required this.onOpen,
    this.onPlay,
    this.playLabel = 'Play',
    this.playAction,
  });

  final ImdbTitle title;
  final VoidCallback onOpen;
  final VoidCallback? onPlay;
  final String playLabel;
  final Widget? playAction;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final details = ref.watch(titleDetailsProvider(title.id)).value;
    // Lists and older pages may hold less than the details do.
    final t = details?.title ?? title;
    final upcoming = ref.awaitsTitle(t, released: details?.releaseDate);
    return PreviewCard(
      title: t.title,
      artwork: TitleBackdrop(title: t, waitForBackdrop: true),
      rating: t.rating?.toStringAsFixed(1),
      facts: [
        MetaItem(kindLabel(t), icon: kindIcon(t)),
        if (yearLabel(t) case final year?) MetaItem(year),
        if (lengthLabel(t, details) case final length?) MetaItem(length),
        if (details?.certificate case final rated?) MetaItem(rated),
      ],
      genres: t.genres.take(3).toList(),
      synopsis: t.plot,
      primaryLabel: playLabel,
      primaryAction: upcoming
          ? UpcomingButton(t, released: details?.releaseDate)
          : playAction,
      onPrimary: onPlay,
      onOpen: onOpen,
      stamp: ListBadge(titleId: t.id),
      extraActions: [
        ListButton(title: t, compact: true),
        // A series downloads by episode, from its episodes.
        if (t.canHaveEpisodes != true && onPlay != null && !upcoming)
          DownloadButton(item: PlaybackItem(title: t)),
      ],
    );
  }
}

/// Hover preview for one episode, led by its still.
class EpisodePreview extends ConsumerWidget {
  const EpisodePreview({
    super.key,
    required this.series,
    required this.episode,
    required this.artwork,
    required this.onOpen,
    this.season,
    this.onOpenSeries,
    this.onPlay,
  });

  final ImdbTitle series;
  final ImdbEpisode episode;

  /// The season it was listed under, where it names none itself.
  final int? season;
  final Widget artwork;
  final VoidCallback? onOpen;

  /// Opens the series the episode is named under; null on its own page.
  final VoidCallback? onOpenSeries;
  final VoidCallback? onPlay;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final e = episode.title;
    final item = PlaybackItem.episode(series, episode, season: season);
    final aired = episode.releaseDate?.dateTime;
    final upcoming = ref.awaitsEpisode(episode);
    // Torrents are searched for by number.
    final searchable = upcoming && episode.episodeNumber != null;
    final playing = ref.watch(
      nowPlayingProvider.select((now) => now?.id == e.id),
    );
    final started = ref.watch(partlyWatchedProvider(e.id));
    return PreviewCard(
      eyebrow: series.title,
      onEyebrow: onOpenSeries,
      title: e.title,
      badge: episodeCode(item.season, item.episode),
      rating: e.rating?.toStringAsFixed(1),
      artwork: artwork,
      facts: [
        if (started != null && !upcoming)
          MetaItem(
            '${stampLabel(started.remaining)} left',
            icon: Icons.timelapse_rounded,
          ),
        if (aired != null)
          MetaItem(
            upcoming ? 'Airs ${dateLabel(aired)}' : relativeDay(aired),
            icon: Icons.event_outlined,
          )
        else if (upcoming)
          const MetaItem('Not aired yet', icon: Icons.event_outlined),
        if (e.runtimeSeconds case final s?)
          MetaItem(
            stampLabel(Duration(seconds: s)),
            icon: Icons.schedule_rounded,
            technical: true,
          ),
      ],
      synopsis: e.plot,
      primaryLabel: playing
          ? 'Back to player'
          : searchable
          ? searchAnywayLabel
          : upcoming
          ? 'Not aired yet'
          : started != null
          ? 'Resume episode'
          : 'Play episode',
      primaryIcon: playing
          ? Icons.graphic_eq_rounded
          : searchable
          ? Icons.search_rounded
          : upcoming
          ? Icons.event_outlined
          : Icons.play_arrow_rounded,
      onPrimary: playing
          ? ref.returnToPlayer
          : searchable
          ? () => ref.searchEpisodeAnyway(series, episode, season: season)
          : upcoming
          ? null
          : onPlay,
      onOpen: onOpen,
      // Nothing to download before it airs.
      extraActions: [
        if (onPlay != null && !upcoming) DownloadButton(item: item),
      ],
    );
  }
}
