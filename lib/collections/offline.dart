import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../downloads/manager.dart';
import '../library/group_offline.dart';
import '../library/notifier.dart';

/// Names a set of movies for [moviesOfflineProvider]: equal sets, equal keys.
String moviesKey(Iterable<String> ids) => (ids.toList()..sort()).join(' ');

/// Where the movies named by a [moviesKey] stand offline, taken together.
final moviesOfflineProvider = Provider.autoDispose.family<GroupOffline, String>(
  (ref, key) {
    final ids = key.split(' ').toSet();
    return GroupOffline.of(
      entries: [
        for (final e in ref.watch(libraryProvider))
          if (ids.contains(e.id)) e,
      ],
      copying: [
        for (final c in ref.watch(copyingProvider).values)
          if (ids.contains(c.entry.id)) c,
      ],
      all: ref.watch(downloadsProvider).value ?? const [],
      finding: ref.watch(
        planningProvider.select((planning) => planning.any(ids.contains)),
      ),
      queueing: false,
    );
  },
);
