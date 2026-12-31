import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../imdb/models.dart';
import '../../../../player/models.dart';
import '../../../components/cards/card_parts.dart';
import '../../../shared/title_format.dart';
import '../featured_section.dart';

/// What the billboard says about one title, from what its row already holds.
class BillboardInfo {
  const BillboardInfo({
    required this.id,
    required this.show,
    required this.facts,
    this.synopsis,
  });

  /// [lead] says why it is here, e.g. its place in the chart.
  factory BillboardInfo.title(ImdbTitle t, {MetaItem? lead}) => BillboardInfo(
    id: t.id,
    show: t,
    facts: [
      ?lead,
      ...spotlightFacts(t, compact: true),
      if (t.genres.isNotEmpty) MetaItem(t.genres.take(2).join(', ')),
    ],
    synopsis: t.plot,
  );

  /// A movie or an episode, the latter under its series' name.
  factory BillboardInfo.item(
    PlaybackItem item, {
    List<MetaItem> facts = const [],
  }) => BillboardInfo(
    id: item.id,
    show: item.series ?? item.title,
    facts: [
      if (item.isEpisode) ...[
        MetaItem(episodeCode(item.season, item.episode), technical: true),
        MetaItem(item.name),
      ] else if (yearLabel(item.title) case final year?)
        MetaItem(year),
      ...facts,
    ],
    synopsis: item.title.plot,
  );

  /// Of the movie or episode; [show] may stand on several tiles.
  final String id;

  /// Whose name and artwork are shown.
  final ImdbTitle show;
  final List<MetaItem> facts;

  /// Null to show what the title's details say.
  final String? synopsis;
}

/// The tile the viewer has settled on in the rows, which the billboard then
/// describes; null while it features a title of its own.
final browsedProvider = NotifierProvider<Browsed, BillboardInfo?>(Browsed.new);

class Browsed extends Notifier<BillboardInfo?> {
  /// How long focus rests on a tile before the billboard turns to it, so
  /// moving quickly along a row loads nothing for the tiles passed.
  static const settle = Duration(milliseconds: 300);

  Timer? _settling;

  @override
  BillboardInfo? build() {
    ref.onDispose(() => _settling?.cancel());
    return null;
  }

  void show(BillboardInfo info) {
    _settling?.cancel();
    if (state?.id == info.id) return;
    _settling = Timer(settle, () => state = info);
  }

  /// Back to the featured title, at once.
  void clear() {
    _settling?.cancel();
    state = null;
  }
}

/// Tells the billboard when the tile in it is focused. Adds no stop.
class BrowsedTile extends ConsumerWidget {
  const BrowsedTile({super.key, required this.info, required this.child});

  final BillboardInfo info;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Focus(
    canRequestFocus: false,
    skipTraversal: true,
    includeSemantics: false,
    onFocusChange: (focused) {
      if (focused) ref.read(browsedProvider.notifier).show(info);
    },
    child: child,
  );
}
