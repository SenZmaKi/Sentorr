import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../imdb/models.dart';
import '../../../imdb/providers.dart';
import '../../shared/title_format.dart';
import '../../shared/title_icons.dart';
import '../../../player/models.dart';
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
    final t = title;
    final details = ref.watch(titleDetailsProvider(t.id)).value;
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
      primaryAction: playAction,
      onPrimary: onPlay,
      onOpen: onOpen,
      stamp: ListBadge(titleId: t.id),
      extraActions: [
        ListButton(title: t, compact: true),
        // A series downloads by episode, from its episodes.
        if (t.canHaveEpisodes != true && onPlay != null)
          DownloadButton(item: PlaybackItem(title: t), menu: false),
      ],
    );
  }
}

/// Hover preview for one episode, led by its still.
class EpisodePreview extends StatelessWidget {
  const EpisodePreview({
    super.key,
    required this.series,
    required this.episode,
    required this.artwork,
    required this.onOpen,
    this.onOpenSeries,
    this.onPlay,
  });

  final ImdbTitle series;
  final ImdbEpisode episode;
  final Widget artwork;
  final VoidCallback onOpen;

  /// Opens the series the episode is named under; null on its own page.
  final VoidCallback? onOpenSeries;
  final VoidCallback? onPlay;

  @override
  Widget build(BuildContext context) {
    final e = episode.title;
    final aired = episode.releaseDate?.dateTime;
    return PreviewCard(
      eyebrow: series.title,
      onEyebrow: onOpenSeries,
      title: e.title,
      badge: episodeCode(episode.seasonNumber, episode.episodeNumber),
      rating: e.rating?.toStringAsFixed(1),
      artwork: artwork,
      facts: [
        if (aired != null)
          MetaItem(relativeDay(aired), icon: Icons.event_outlined),
        if (e.runtimeSeconds case final s?)
          MetaItem(
            stampLabel(Duration(seconds: s)),
            icon: Icons.schedule_rounded,
            technical: true,
          ),
      ],
      synopsis: e.plot,
      primaryLabel: 'Play episode',
      onPrimary: onPlay,
      onOpen: onOpen,
      // Nothing to download before it airs.
      extraActions: [
        if (onPlay != null)
          DownloadButton(
            item: PlaybackItem.episode(series, episode),
            menu: false,
          ),
      ],
    );
  }
}
