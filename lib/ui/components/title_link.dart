import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../imdb/models.dart';
import '../../player/models.dart';
import '../shared/play_route.dart';
import '../shared/title_route.dart';
import 'cards/title_poster.dart';
import 'cards/title_preview.dart';
import 'title_artwork.dart';
import 'hover_preview.dart';
import 'inline_link.dart';

/// A title reference with its own navigation target, even inside a play tile.
/// Uses the same preview as posters; touch can long-press for details.
class TitleLink extends ConsumerWidget {
  const TitleLink({
    super.key,
    required this.title,
    required this.child,
    this.season,
    this.beforeOpen,
    this.preview = true,
    this.episode,
    this.section,
  });

  /// Names [item]: the movie, or the episode within its series.
  TitleLink.item(
    PlaybackItem item, {
    super.key,
    required this.child,
    this.beforeOpen,
    this.preview = true,
  }) : title = item.series ?? item.title,
       season = item.season,
       section = null,
       episode = item.isEpisode
           ? ImdbEpisode(
               title: item.title,
               seasonNumber: item.season,
               episodeNumber: item.episode,
             )
           : null;

  final ImdbTitle title;
  final Widget child;
  final int? season;

  /// Episode references preview and reveal the episode within its series.
  final ImdbEpisode? episode;

  /// The part of the page the link names, e.g. a season's episodes; null
  /// opens its top.
  final TitleSection? section;

  /// Player headings use a plain link without a floating preview.
  final bool preview;

  /// Player chrome docks playback before revealing the title page.
  final VoidCallback? beforeOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void open() {
      beforeOpen?.call();
      ref.openTitle(
        title,
        season: episode?.seasonNumber ?? season,
        episodeId: episode?.title.id,
        section: section,
      );
    }

    void openSeries() {
      beforeOpen?.call();
      ref.openTitle(title, season: episode?.seasonNumber ?? season);
    }

    final link = InlineLink(
      onTap: open,
      semanticLabel: 'More info about ${episode?.title.title ?? title.title}',
      child: child,
    );
    if (!preview) return link;
    return HoverPreview(
      width: 360,
      preview: (_) => episode != null
          ? EpisodePreview(
              series: title,
              episode: episode!,
              artwork: episode!.title.poster != null
                  ? TitleArtwork(image: episode!.title.poster)
                  : TitleBackdrop(title: title),
              onOpen: open,
              onOpenSeries: openSeries,
              onPlay:
                  episode!.releaseDate?.dateTime?.isAfter(DateTime.now()) ==
                      true
                  ? null
                  : () => ref.playEpisode(title, episode!, season: season),
            )
          : PickUpPreview(
              title: title,
              onOpen: open,
              onPlay: () => ref.playOrPickUp(title),
            ),
      child: HoverPreviewTrigger(child: link),
    );
  }
}
