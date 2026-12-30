import 'package:flutter/material.dart';

import '../../../collections/models.dart';
import '../../../lists/models.dart';
import '../../components/cards/card_parts.dart';
import '../../components/cards/poster_card.dart';
import '../../components/title_artwork.dart';

/// A collection's movies on a list as one poster, its band counting them.
/// Tapping it shows them after it, or puts them away again.
class CollectionPoster extends StatelessWidget {
  const CollectionPoster({
    super.key,
    required this.group,
    required this.open,
    required this.onToggle,
  });

  final CollectionGroup<ListEntry> group;
  final bool open;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final count = '${group.items.length} movies';
    final action = open ? 'Hide movies' : 'Show movies';
    return PosterCard(
      title: group.name,
      meta: const [MetaItem('Collection', icon: Icons.video_library_outlined)],
      artwork: TitleArtwork(image: group.items.first.title.poster),
      ribbon: PosterRibbon(
        label: count,
        detail: MetaItem(
          action,
          icon: open ? Icons.expand_less_rounded : Icons.expand_more_rounded,
        ),
      ),
      semanticLabel: '${group.name}, $count, $action',
      onTap: onToggle,
    );
  }
}
