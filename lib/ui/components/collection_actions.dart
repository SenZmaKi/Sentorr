import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../collections/models.dart';
import '../../collections/offline.dart';
import '../../collections/watched.dart';
import '../../library/download_place.dart';
import '../../library/models.dart';
import '../../library/notifier.dart';
import '../../lists/notifier.dart';
import '../../watching/notifier.dart';
import '../shared/collection_download_actions.dart';
import '../shared/group_deletion.dart';
import '../shared/theme/theme.dart';
import 'buttons.dart';
import 'group_download_button.dart';
import 'group_watched_button.dart';

/// What a season offers its episodes, for a collection's movies: planning
/// those on no list yet, marking them all watched and downloading them.
class CollectionActions extends ConsumerWidget {
  const CollectionActions(this.collection, {super.key, this.iconOnly = false});

  final MovieCollection collection;
  final bool iconOnly;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final released = collection.released;
    final group = ref.watch(moviesOfflineProvider(moviesKey(released)));
    final unlisted = [
      for (final t in collection.titles)
        if (ref.watch(watchStatusProvider(t.id)) == null &&
            !ref.watch(movieSeenProvider(t.id)))
          t,
    ];
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: Space.s4,
      children: [
        SIconButton(
          icon: unlisted.isEmpty
              ? Icons.bookmark_added_outlined
              : Icons.bookmark_add_outlined,
          tooltip: unlisted.isEmpty
              ? 'Every movie is on your lists'
              : unlisted.length == collection.titles.length
              ? 'Plan to watch this collection'
              : 'Plan to watch the rest',
          onPressed: unlisted.isEmpty
              ? null
              : () => ref.read(watchListsProvider.notifier).plan(unlisted),
        ),
        if (released.isNotEmpty) ...[
          GroupWatchedButton(
            name: 'this collection',
            seen: collectionSeen(ref, collection),
            clearing: 'Its movies come off your Completed list.',
            onMark: (watched) {
              final lists = ref.read(watchListsProvider.notifier);
              return watched
                  ? lists.completeCollection(collection)
                  : lists.uncompleteCollection(
                      collection,
                      ref.read(watchHistoryProvider),
                    );
            },
          ),
          GroupDownloadButton(
            group: group,
            complete: released
                .map((id) => ref.watch(offlineStateProvider(id)))
                .toList()
                .every((s) => s is Downloaded),
            iconOnly: iconOnly,
            noun: 'collection',
            name: 'this collection',
            place: DownloadedCollection(released),
            onDownload: () => ref.downloadCollection(context, collection),
            onPause: (pause) =>
                ref.pauseCollection(collection.id, group.downloadIds, pause),
            onCancel: () =>
                ref.cancelCollection(context, collection.name, released),
            onDelete: () =>
                ref.deleteCollection(context, collection.name, released),
          ),
        ],
      ],
    );
  }
}
