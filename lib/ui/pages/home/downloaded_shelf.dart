import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../home/downloaded.dart';
import '../../../library/models.dart';
import '../../../player/models.dart';
import '../../../sync/elsewhere.dart';
import '../../components/cards/card_parts.dart';
import '../../components/cards/episode_card.dart';
import '../../components/title_artwork.dart';
import '../../components/title_link.dart';
import '../../shared/download_actions.dart';
import '../../shared/play_route.dart';
import '../../shared/title_format.dart';
import 'async_shelf.dart';
import 'home_layout.dart';
import 'tv/billboard_info.dart';
import 'tv/item_preview.dart';
import '../../components/device_icon.dart';

/// Finished downloads, shown while offline: everything here plays.
class DownloadedShelf extends ConsumerWidget {
  const DownloadedShelf({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return AsyncShelf<LibraryEntry>(
      icon: Icons.download_done_rounded,
      title: 'Downloaded',
      subtitle: HomeLayout.of(context).tv ? null : 'Plays without a connection',
      count: (n) => '$n ready',
      items: AsyncData(ref.watch(finishedDownloadsProvider)),
      spec: HomeLayout.of(context).episode,
      onRetry: () {},
      idOf: (e) => e.id,
      infoOf: (e, _) => BillboardInfo.item(
        e.item,
        facts: const [
          MetaItem('Downloaded', icon: Icons.download_done_rounded),
        ],
      ),
      cardBuilder: (context, entry, _) {
        return _card(
          context,
          entry.item,
          MetaItem(
            sizeLabel(entry.release.sizeBytes),
            icon: Icons.save_outlined,
            technical: true,
          ),
          onTap: () => ref.playDownload(entry),
        );
      },
    );
  }
}

/// What paired devices in reach have finished, shown while offline: it
/// plays over the local network.
class NearbyShelf extends ConsumerWidget {
  const NearbyShelf({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => AsyncShelf<Elsewhere>(
    icon: Icons.devices_rounded,
    title: 'On your other devices',
    subtitle: HomeLayout.of(context).tv
        ? null
        : 'Plays over your local network',
    count: (n) => '$n ready',
    items: AsyncData(ref.watch(nearbyDownloadsProvider)),
    spec: HomeLayout.of(context).episode,
    onRetry: () {},
    idOf: (e) => e.item.id,
    infoOf: (e, _) => BillboardInfo.item(
      e.item,
      facts: [MetaItem('On ${e.device}', icon: deviceIcon(e.kind))],
    ),
    cardBuilder: (context, e, _) => _card(
      context,
      e.item,
      MetaItem(e.device, icon: deviceIcon(e.kind)),
      onTap: () => ref.playItem(e.item),
    ),
  );
}

EpisodeCard _card(
  BuildContext context,
  PlaybackItem item,
  MetaItem fact, {
  required VoidCallback onTap,
}) {
  final series = item.series;
  final tv = HomeLayout.of(context).tv;
  return EpisodeCard(
    showPlot: !tv,
    preview: tv
        ? (_) => ItemPreview(
            item: item,
            facts: [fact],
            playLabel: 'Play',
            onPlay: onTap,
          )
        : null,
    series: series?.title ?? kindLabel(item.title),
    code: series == null
        ? yearLabel(item.title)
        : episodeCode(item.season, item.episode),
    seriesLink: series == null
        ? null
        : TitleLink(
            title: series,
            season: item.season,
            child: CardEyebrow(series.title),
          ),
    name: item.name,
    nameLink: TitleLink.item(item, child: CardTitle(item.name, large: true)),
    meta: [fact],
    duration: item.runtime == null ? null : stampLabel(item.runtime!),
    plot: item.title.plot,
    artwork: series != null && item.title.poster != null
        ? TitleArtwork(image: item.title.poster)
        : TitleBackdrop(title: series ?? item.title),
    onTap: onTap,
  );
}
