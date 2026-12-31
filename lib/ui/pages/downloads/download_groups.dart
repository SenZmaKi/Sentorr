import 'package:flutter/material.dart';

import '../../../collections/models.dart';
import '../../../downloads/models.dart';
import '../../../following/models.dart';
import '../../../library/download_place.dart';
import '../../../library/models.dart';
import '../../components/remote/remote.dart';
import '../../shared/theme/theme.dart';
import 'download_destination.dart';
import 'download_row.dart';
import 'transfer_facts.dart';

/// A library entry with its download and where it stands.
typedef DownloadView = ({
  LibraryEntry entry,
  DownloadItem? download,
  OfflineState state,
});

/// What identifies a group of [seasonGroups] as its rows change: the same
/// while a collection gains or loses a movie.
Key groupKey(
  List<DownloadView> group, [
  DownloadCollections collections = const {},
]) {
  final item = group.first.entry.item;
  if (item.series case final series?) {
    return ValueKey('${series.id}:${item.season}');
  }
  final collection = collections[item.id];
  return ValueKey(collection == null ? item.id : 'collection:${collection.id}');
}

/// The collection each downloaded movie shares with another, by IMDb id.
typedef DownloadCollections = Map<String, CollectionGroup<DownloadView>>;

DownloadCollections downloadCollections(
  Iterable<DownloadView> views,
  Map<String, CollectionPlace> places,
) => {
  for (final group in groupByCollection(
    views,
    (v) => v.entry.item.isEpisode ? null : v.entry.id,
    places,
  ).groups)
    for (final v in group.items) v.entry.id: group,
};

/// [views] by season, each in episode order, and by collection, in release
/// order; any other movie is its own group.
List<List<DownloadView>> seasonGroups(
  List<DownloadView> views, [
  DownloadCollections collections = const {},
]) {
  final groups = <String, List<DownloadView>>{};
  for (final v in views) {
    final item = v.entry.item;
    final key = item.series == null
        ? switch (collections[item.id]) {
            final collection? => 'collection:${collection.id}',
            null => item.id,
          }
        : '${item.series!.id}:season:${item.season}';
    groups.putIfAbsent(key, () => []).add(v);
  }
  for (final group in groups.values) {
    if (collections[group.first.entry.id] case final collection?) {
      final order = [for (final v in collection.items) v.entry.id];
      group.sort(
        (a, b) => order.indexOf(a.entry.id) - order.indexOf(b.entry.id),
      );
      continue;
    }
    group.sort(
      (a, b) =>
          (a.entry.item.episode ?? 0).compareTo(b.entry.item.episode ?? 0),
    );
  }
  return groups.values.toList();
}

/// Movies first, ungrouped; then each collection, then each series, its
/// episodes in order.
List<(String?, List<DownloadView>)> seriesGroups(
  List<DownloadView> views, [
  DownloadCollections collections = const {},
]) {
  final movies = [
    for (final v in views)
      if (!v.entry.item.isEpisode && !collections.containsKey(v.entry.id)) v,
  ];
  final together = [
    for (final v in views)
      if (collections.containsKey(v.entry.id)) v,
  ];
  final series = <String, List<DownloadView>>{};
  for (final v in views) {
    final s = v.entry.item.series;
    if (s != null) series.putIfAbsent(s.id, () => []).add(v);
  }
  int season(DownloadView v) => v.entry.item.season ?? 0;
  int episode(DownloadView v) => v.entry.item.episode ?? 0;
  return [
    if (movies.isNotEmpty) (null, movies),
    for (final group in seasonGroups(together, collections))
      (collections[group.first.entry.id]!.name, group),
    for (final value in series.values)
      (
        value.first.entry.item.series!.title,
        value..sort(
          (a, b) => compareEpisodes(
            (season: season(a), episode: episode(a)),
            (season: season(b), episode: episode(b)),
          ),
        ),
      ),
  ];
}

/// The ids of [views] as a tab lists them: grouped by series first where
/// [bySeries], as Complete is.
List<String> shownOrder(
  List<DownloadView> views,
  DownloadCollections collections, {
  bool bySeries = false,
}) => [
  for (final group
      in bySeries
          ? [
              for (final (_, all) in seriesGroups(views, collections))
                ...seasonGroups(all, collections),
            ]
          : seasonGroups(views, collections))
    for (final v in group) v.entry.id,
];

int totalBytes(List<DownloadView> views) =>
    views.fold(0, (sum, v) => sum + sizeOf(v.entry, v.download, v.state));

/// [views] as rows on the page plane, divided.
class DownloadRows extends StatelessWidget {
  const DownloadRows(
    this.views, {
    super.key,
    required this.first,
    required this.compact,
  });

  final List<DownloadView> views;

  /// The first row's place among all a remote steps through.
  final int first;
  final bool compact;

  @override
  Widget build(BuildContext context) => DownloadDestination(
    isAt: (place) =>
        place is! DownloadedItem &&
        views.any((v) => place.covers(v.entry.item)),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, v) in views.indexed) ...[
          if (i > 0) Divider(key: ValueKey('divider-${v.entry.id}')),
          // Keyed, so focus stays on its item as others come and go.
          DownloadDestination(
            key: ValueKey(v.entry.id),
            isAt: (place) =>
                place is DownloadedItem && place.covers(v.entry.item),
            child: FocusItem(
              index: first + i,
              id: v.entry.id,
              child: DownloadRow(
                entry: v.entry,
                state: v.state,
                download: v.download,
                compact: compact,
              ),
            ),
          ),
        ],
      ],
    ),
  );
}

/// A tab with nothing in it: a glyph, what is missing and how to start.
class DownloadsEmpty extends StatelessWidget {
  const DownloadsEmpty({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
  });

  final IconData icon;
  final String title, message;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: Space.s96),
      child: Column(
        children: [
          Icon(icon, size: 40, color: c.foregroundMuted),
          const SizedBox(height: Space.s16),
          Text(
            title,
            textAlign: TextAlign.center,
            style: context.type.title.copyWith(color: c.foreground),
          ),
          const SizedBox(height: Space.s8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Text(
              message,
              textAlign: TextAlign.center,
              style: context.type.body.copyWith(color: c.foregroundSecondary),
            ),
          ),
        ],
      ),
    );
  }
}
