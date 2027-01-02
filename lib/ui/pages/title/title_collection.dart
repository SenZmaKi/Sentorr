import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../collections/models.dart';
import '../../../collections/watched.dart';
import '../../../imdb/models.dart';
import '../../../player/models.dart';
import '../../components/cards/card_parts.dart';
import '../../components/cards/episode_row.dart';
import '../../components/cards/title_poster.dart';
import '../../components/collection_actions.dart';
import '../../components/download_button.dart';
import '../../components/elsewhere_control.dart';
import '../../components/section_header.dart';
import '../../components/selection/selection.dart';
import '../../components/selection/selection_item.dart';
import '../../components/title_artwork.dart';
import '../../components/title_link.dart';
import '../../shared/layout/adaptive.dart';
import '../../shared/play_route.dart';
import '../../shared/theme/theme.dart';
import '../../shared/title_format.dart';
import '../../shared/title_route.dart';
import 'route_memory.dart';
import 'row_columns.dart';
import 'title_selection.dart';

/// The movies made to follow one another that [titleId] is one of, laid out
/// as a series' episodes are: every movie in release order, each to play,
/// open or download, with what can be done to all of them above.
class TitleCollection extends StatelessWidget {
  const TitleCollection({
    super.key,
    required this.titleId,
    required this.collection,
  });

  final String titleId;
  final MovieCollection collection;

  @override
  Widget build(BuildContext context) => RouteSection(
    id: 'collection',
    child: SelectionSource(
      group: collection.id,
      ids: [for (final t in collection.out) t.id],
      actions: (ref, ids) => movieSelectionActions(ref, collection, ids),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(
            icon: Icons.video_library_outlined,
            title: 'Collection',
            subtitle: collection.name,
            count: '${collection.titles.length} movies',
          ),
          const SizedBox(height: Space.s16),
          Row(
            children: [
              Expanded(
                child: Text(
                  'In release order',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.type.bodySmall.copyWith(
                    color: context.colors.foregroundMuted,
                  ),
                ),
              ),
              const SizedBox(width: Space.s8),
              // Lines up with the rows' download buttons.
              Padding(
                padding: const EdgeInsets.only(right: Space.s12),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: Space.s4,
                  children: [
                    SelectButton(labelled: context.input == InputMode.remote),
                    CollectionActions(collection),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: Space.s12),
          RowColumns(
            ids: [for (final t in collection.titles) t.id],
            entry: titleId,
            rows: (compact) => [
              for (final (i, t) in collection.titles.indexed)
                _MovieRow(
                  t,
                  number: i + 1,
                  here: t.id == titleId,
                  released: collection.released.contains(t.id),
                  compact: compact,
                ),
            ],
          ),
        ],
      ),
    ),
  );
}

class _MovieRow extends ConsumerWidget {
  const _MovieRow(
    this.title, {
    required this.number,
    required this.here,
    required this.released,
    required this.compact,
  });

  final ImdbTitle title;

  /// Its place in release order.
  final int number;

  /// The movie whose page this is.
  final bool here;
  final bool released, compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = title;
    final name = CardTitle(t.title, large: true);
    final VoidCallback? play = released ? () => ref.playOrPickUp(t) : null;
    void open() => ref.openTitle(t);
    return EpisodeRow(
      code: '$number',
      name: t.title,
      selectionId: t.id,
      nameLink: here ? name : TitleLink(title: t, preview: false, child: name),
      compact: compact,
      meta: [
        if (here) const MetaItem('This movie', icon: Icons.place_outlined),
        if (released)
          MetaItem(yearLabel(t) ?? 'Released')
        else
          MetaItem(
            t.releaseYear == null ? 'Announced' : 'Coming ${t.releaseYear}',
            icon: Icons.event_outlined,
          ),
        if (t.rating != null)
          MetaItem(
            t.rating!.toStringAsFixed(1),
            icon: Icons.star_rounded,
            technical: true,
          ),
        ?elsewhereFact(ref, t.id),
        if (ref.watch(movieSeenProvider(t.id)))
          const MetaItem('Watched', icon: Icons.check_rounded),
      ],
      plot: t.plot,
      duration: t.runtimeSeconds == null
          ? null
          : stampLabel(Duration(seconds: t.runtimeSeconds!)),
      artwork: TitleBackdrop(title: t),
      semanticLabel: released ? 'Play ${t.title}' : 'Open ${t.title}',
      onTap: play ?? (here ? null : open),
      trailing: released ? DownloadButton(item: PlaybackItem(title: t)) : null,
      preview: here
          ? null
          : (_) => PickUpPreview(title: t, onOpen: open, onPlay: play),
    );
  }
}
