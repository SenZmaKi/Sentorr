import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../home/series_updates.dart';
import '../../../lists/models.dart';
import '../../../lists/notifier.dart';
import '../../components/navigation.dart';
import '../../shared/title_icons.dart';

/// What the Lists page shows: one of the lists, everything watched by day, or
/// the new-episode switches for the series being watched.
enum ListsSection {
  watching(WatchStatus.watching),
  rewatching(WatchStatus.rewatching),
  planned(WatchStatus.planned),
  paused(WatchStatus.paused),
  dropped(WatchStatus.dropped),
  completed(WatchStatus.completed),
  history(null),
  newEpisodes(null);

  const ListsSection(this.status);

  /// Null for [history] and [newEpisodes], which are not lists.
  final WatchStatus? status;

  static ListsSection of(WatchStatus status) =>
      values.firstWhere((s) => s.status == status);

  String get label => switch (this) {
    history => 'History',
    newEpisodes => 'New episodes',
    _ => status!.label,
  };
  IconData get icon => switch (this) {
    history => Icons.history_rounded,
    newEpisodes => Icons.notifications_outlined,
    _ => statusIcon(status!),
  };
}

/// The section the viewer is looking at; kept while they browse elsewhere.
final listsSectionProvider =
    NotifierProvider<ListsSectionNotifier, ListsSection>(
      ListsSectionNotifier.new,
    );

class ListsSectionNotifier extends Notifier<ListsSection> {
  @override
  ListsSection build() => ListsSection.watching;

  void pick(ListsSection section) => state = section;
}

/// How many titles each section holds; New episodes counts the series listed
/// there with something new. History only grows, so it goes uncounted.
final sectionCountsProvider = Provider<Map<ListsSection, int>>((ref) {
  final counts = {for (final s in ListsSection.values) s: 0};
  for (final e in ref.watch(watchListsProvider)) {
    final section = ListsSection.of(e.status!);
    counts[section] = counts[section]! + 1;
  }
  counts[ListsSection.newEpisodes] =
      ref.watch(newReleasesProvider).value?.length ?? 0;
  return counts;
});

/// What stands beside each section's name; null for nothing. New episodes
/// tells a check still running ("…") and one that could not finish ("?", or
/// "3+") from there being nothing new.
final sectionTallyProvider = Provider<Map<ListsSection, String?>>((ref) {
  final counts = ref.watch(sectionCountsProvider);
  final (checking, failed) = ref.watch(
    releaseCheckProvider.select((c) => (c.checking > 0, c.failed.isNotEmpty)),
  );
  return {
    for (final s in ListsSection.values)
      s: switch (counts[s]!) {
        0 when s != ListsSection.newEpisodes => null,
        0 => failed ? '?' : (checking ? '…' : null),
        final n when s == ListsSection.newEpisodes && failed => '$n+',
        final n => '$n',
      },
  };
});

/// The sections as tabs, for windows too narrow for the rail. They outgrow
/// a phone, so the row scrolls rather than squeezes.
class ListTabs extends ConsumerWidget {
  const ListTabs({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tallies = ref.watch(sectionTallyProvider);
    return Align(
      alignment: Alignment.centerLeft,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: SegmentedTabs(
          value: ref.watch(listsSectionProvider),
          segments: {
            for (final s in ListsSection.values)
              s: [s.label, ?tallies[s]].join('  '),
          },
          onChanged: ref.read(listsSectionProvider.notifier).pick,
        ),
      ),
    );
  }
}
