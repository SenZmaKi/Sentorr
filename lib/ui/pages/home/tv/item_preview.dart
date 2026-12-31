import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../player/models.dart';
import '../../../components/buttons.dart';
import '../../../components/cards/card_parts.dart';
import '../../../components/cards/preview_card.dart';
import '../../../components/list_button.dart';
import '../../../components/title_artwork.dart';
import '../../../shared/title_format.dart';
import '../../../shared/title_route.dart';

/// What holding a card that plays [item] offers with a remote, in place of
/// the links other inputs find on the card.
class ItemPreview extends ConsumerWidget {
  const ItemPreview({
    super.key,
    required this.item,
    required this.facts,
    required this.playLabel,
    required this.onPlay,
    this.onRemove,
  });

  final PlaybackItem item;
  final List<MetaItem> facts;
  final String playLabel;
  final VoidCallback onPlay;

  /// Takes it off the row it is in.
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final series = item.series;
    final show = series ?? item.title;
    return PreviewCard(
      title: item.name,
      eyebrow: series?.title,
      onEyebrow: series == null
          ? null
          : () => ref.openTitle(series, season: item.season),
      badge: series == null ? null : episodeCode(item.season, item.episode),
      rating: item.title.rating?.toStringAsFixed(1),
      artwork: TitleBackdrop(title: show, waitForBackdrop: true),
      facts: facts,
      synopsis: item.title.plot ?? show.plot,
      primaryLabel: playLabel,
      onPrimary: onPlay,
      onOpen: () => ref.openTitle(
        show,
        season: item.season,
        episodeId: item.isEpisode ? item.id : null,
      ),
      extraActions: [
        SButton(
          label: 'Details',
          icon: Icons.info_outline_rounded,
          onPressed: () => ref.openTitle(
            show,
            season: item.season,
            episodeId: item.isEpisode ? item.id : null,
          ),
        ),
        ListButton(title: show, compact: true),
        if (onRemove != null)
          SButton(
            label: 'Remove',
            icon: Icons.close_rounded,
            onPressed: onRemove,
          ),
      ],
    );
  }
}
