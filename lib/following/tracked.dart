import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../lists/models.dart';
import '../lists/notifier.dart';
import 'models.dart';
import 'notifier.dart';
import 'releases.dart';

/// Series being watched or rewatched, with how far the viewer is: the ones
/// checked for new episodes, told about and downloaded automatically.
final trackedSeriesProvider = Provider<List<FollowedSeries>>(
  (ref) => _listed(ref, const {WatchStatus.watching, WatchStatus.rewatching}),
);

/// Completed series, checked for new seasons and told about while their
/// notifications are on. Nothing of theirs downloads by itself.
final completedSeriesProvider = Provider<List<FollowedSeries>>(
  (ref) => _listed(ref, const {WatchStatus.completed}),
);

/// Every series whose new episodes are news to the viewer.
final newsSeriesProvider = Provider<List<FollowedSeries>>(
  (ref) => [
    ...ref.watch(trackedSeriesProvider),
    for (final s in ref.watch(completedSeriesProvider))
      if (s.notify && !s.manual) s,
  ].where(mayHaveNews).toList(),
);

List<FollowedSeries> _listed(Ref ref, Set<WatchStatus> statuses) {
  final watching = ref
      .watch(
        watchListsProvider.select(
          (all) => [
            for (final e in all)
              if (statuses.contains(e.status)) e.id,
          ].join(','),
        ),
      )
      .split(',')
      .toSet();
  return [
    for (final s in ref.watch(followedSeriesProvider))
      if (watching.contains(s.id)) s,
  ];
}
