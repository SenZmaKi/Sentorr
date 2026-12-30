import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../lists/models.dart';
import '../lists/notifier.dart';
import 'notifier.dart';

/// Whether [seriesId] is watched but its latest episode is not known yet,
/// so new ones cannot be told apart.
final needsFollowProvider = Provider.autoDispose.family<bool, String>((
  ref,
  seriesId,
) {
  final status = ref.watch(watchStatusProvider(seriesId));
  return (status == WatchStatus.watching || status == WatchStatus.rewatching) &&
      ref.watch(followedProvider(seriesId)) == null;
});

/// Follows [seriesId] where that failed when it went on its list. A failure
/// here is retried like any other lookup, including on reconnecting.
final followSetupProvider = FutureProvider.autoDispose.family<void, String>((
  ref,
  seriesId,
) async {
  if (!ref.watch(needsFollowProvider(seriesId))) return;
  final title = ref
      .read(watchListsProvider)
      .where((e) => e.id == seriesId)
      .firstOrNull
      ?.title;
  if (title?.canHaveEpisodes != true) return;
  await ref.read(followedSeriesProvider.notifier).follow(title!);
});
