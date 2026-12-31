import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../collections/models.dart';
import '../../../collections/providers.dart';
import '../../../lists/models.dart';
import '../../components/cards/card_parts.dart';
import '../../components/cards/poster_card.dart';
import '../../components/grid_cascade.dart';
import '../../components/motion.dart';
import '../../components/remote/remote.dart';
import 'browse_titles.dart';
import 'collection_poster.dart';
import 'list_poster.dart';
import '../../shared/layout/adaptive.dart';
import '../../shared/theme/theme.dart';
import '../../shared/title_icons.dart';

/// Poster grid of one list's [entries], a sliver that builds only what is
/// near the screen, or a note on how to fill it. Movies of one collection
/// fold into a single poster that opens to show them.
class ListGrid extends ConsumerStatefulWidget {
  const ListGrid({super.key, required this.status, required this.entries});

  final WatchStatus status;
  final List<ListEntry> entries;

  @override
  ConsumerState<ListGrid> createState() => _ListGridState();
}

class _ListGridState extends ConsumerState<ListGrid> {
  // Matches the search grid so posters read the same size everywhere; on a
  // television the room left by the rail would make them half a screen tall.
  static double _tileWidth(BuildContext context, double width) =>
      context.input == InputMode.remote
      ? 160
      : LayoutSize(Size(width, 0))
            .pick(compact: 176.0, medium: 160.0, expanded: 176.0, large: 200.0);
  static const _gap = Space.s16;

  /// Collections showing their movies, by id.
  final _open = <int>{};

  @override
  Widget build(BuildContext context) {
    if (widget.entries.isEmpty) {
      return SliverToBoxAdapter(child: _Empty(widget.status));
    }
    final scaler = MediaQuery.textScalerOf(context);
    final lines = CardLines(scaler);
    // Posters already in place stay put as the list changes around them.
    final cascade = GridCascade(RevealMemory.maybeOf(context) ?? {});
    // Similar long names need telling apart where one line cuts them short.
    final titleLines = context.screen.compact || scaler.scale(10) > 12 ? 2 : 1;
    final tiles = _tiles(ref.watch(collectionPlacesProvider), titleLines);
    final positions = {for (final (i, t) in tiles.indexed) _key(t.$1): i};
    return SliverLayoutBuilder(
      builder: (context, box) {
        final width = box.crossAxisExtent;
        final columns = ((width + _gap) / (_tileWidth(context, width) + _gap))
            .floor()
            .clamp(2, 12);
        final tile = (width - _gap * (columns - 1)) / columns;
        return FocusGroup.grid(
          itemCount: tiles.length,
          columns: columns,
          child: SliverGrid.builder(
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns,
              crossAxisSpacing: _gap,
              mainAxisSpacing: Space.s24,
              mainAxisExtent:
                  tile * 3 / 2 +
                  PosterCard.textHeight(lines, titleLines: titleLines),
            ),
            itemCount: tiles.length,
            // A tile keeps its state and focus as others come and go.
            findChildIndexCallback: (key) =>
                key is ValueKey ? positions[key.value] : null,
            itemBuilder: (context, i) => cascade.tile(
              key: _key(tiles[i].$1),
              index: i,
              columns: columns,
              child: tiles[i].$2,
            ),
          ),
        );
      },
    );
  }

  Object _key(Object tile) => (widget.status, tile);

  /// Each tile and what tells it apart. A collection takes the place of its
  /// first movie on the list, its movies following while it is open.
  List<(Object, Widget)> _tiles(
    Map<String, CollectionPlace> places,
    int titleLines,
  ) {
    Widget poster(ListEntry e) => ListPoster(entry: e, titleLines: titleLines);
    final groups = groupByCollection(
      widget.entries,
      (e) => e.title.canHaveEpisodes == true ? null : e.id,
      places,
    ).groups;
    final groupOf = {
      for (final g in groups)
        for (final e in g.items) e.id: g,
    };
    final placed = <int>{};
    final tiles = <(Object, Widget)>[];
    for (final e in widget.entries) {
      final group = groupOf[e.id];
      if (group == null) {
        tiles.add((e.id, poster(e)));
      } else if (placed.add(group.id)) {
        final open = _open.contains(group.id);
        tiles.add((
          group.id,
          CollectionPoster(
            group: group,
            open: open,
            onToggle: () => setState(
              () => open ? _open.remove(group.id) : _open.add(group.id),
            ),
          ),
        ));
        if (open) {
          tiles.addAll([for (final e in group.items) (e.id, poster(e))]);
        }
      }
    }
    return tiles;
  }
}

class _Empty extends StatelessWidget {
  const _Empty(this.status);

  final WatchStatus status;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.only(top: Space.s64),
      child: Reveal(
        child: Column(
          children: [
            Icon(statusIcon(status), size: 40, color: c.foregroundMuted),
            const SizedBox(height: Space.s12),
            Text(
              switch (status) {
                WatchStatus.watching => 'Nothing in progress',
                WatchStatus.rewatching => 'Nothing being rewatched',
                WatchStatus.completed => 'Nothing completed yet',
                _ => 'Nothing ${status.name}',
              },
              textAlign: TextAlign.center,
              style: context.type.subtitle.copyWith(color: c.foreground),
            ),
            const SizedBox(height: Space.s4),
            Text(
              switch (status) {
                WatchStatus.watching => 'Titles you play show up here.',
                WatchStatus.rewatching =>
                  'Completed titles you play again show up here.',
                WatchStatus.completed =>
                  'Finished movies and titles you mark completed show up here.',
                _ => 'Use Add to list on a title to put it here.',
              },
              textAlign: TextAlign.center,
              style: context.type.bodySmall.copyWith(
                color: c.foregroundSecondary,
              ),
            ),
            const BrowseTitles(),
          ],
        ),
      ),
    );
  }
}
