import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../lists/models.dart';
import '../../../lists/notifier.dart';
import '../../components/content_column.dart';
import '../../components/motion.dart';
import '../../shared/layout/layout_size.dart';
import '../../shared/theme/theme.dart';
import '../home/home_layout.dart';
import '../home/continue_shelf.dart';
import 'list_filter.dart';
import 'list_grid.dart';
import 'list_rail.dart';
import 'list_sections.dart';
import 'new_episodes_panel.dart';

/// The viewer's lists down a rail, like a library, with the chosen one
/// beside it; Watching leads with what can be picked back up. Compact
/// windows put the sections in tabs above instead.
class ListsPage extends ConsumerWidget {
  const ListsPage({super.key});

  /// Rail, gap and grid together: the width of Settings' sidebar and
  /// page, so both sidebars line up when switching between them.
  static const _maxWidth = 1064.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return LayoutBuilder(
      builder: (context, box) {
        final insets = ContentInsets(box.maxWidth);
        if (LayoutSize(box.biggest).compact) {
          // The tabs stay put, so another list is always a tap away.
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(
                  insets.side,
                  insets.gutter,
                  insets.side,
                  Space.s12,
                ),
                child: const ListTabs(),
              ),
              Expanded(
                child: _Section(
                  padding: EdgeInsets.fromLTRB(
                    insets.side,
                    Space.s12,
                    insets.side,
                    insets.gutter,
                  ),
                ),
              ),
            ],
          );
        }
        // As Settings: the rail and its list centre as one block under a
        // cap, clear of the navigation, instead of hugging the left edge.
        final layout = LayoutSize(box.biggest);
        final rail = layout.pick(compact: 200.0, expanded: ListRail.width);
        final gap = layout.pick(compact: Space.s24, expanded: Space.s32);
        return Padding(
          padding: EdgeInsets.fromLTRB(
            insets.gutter,
            insets.gutter,
            insets.gutter,
            0,
          ),
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: _maxWidth),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: rail,
                    // Short windows cannot fit every section.
                    child: const SingleChildScrollView(child: ListRail()),
                  ),
                  SizedBox(width: gap),
                  const Expanded(
                    child: _Section(
                      padding: EdgeInsets.only(bottom: Space.s24),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Fades out the section left behind; the one picked brings its own
/// entrance, its posters cascading in from the top-left.
class _Section extends ConsumerWidget {
  const _Section({required this.padding});

  final EdgeInsets padding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final section = ref.watch(listsSectionProvider);
    return AnimatedSwitcher(
      duration: reduceMotion(context) ? Duration.zero : Motion.panel,
      switchInCurve: Motion.enter,
      switchOutCurve: Motion.change,
      layoutBuilder: (current, previous) =>
          Stack(fit: StackFit.expand, children: [...previous, ?current]),
      // Each visit to a section is fresh, so its entrance plays again.
      child: RevealMemory(
        key: ValueKey(section),
        child: CustomScrollView(
          // Each section returns to where it was left.
          key: PageStorageKey(section),
          slivers: [
            SliverPadding(
              padding: padding,
              sliver: _SectionBody(section.status),
            ),
          ],
        ),
      ),
    );
  }
}

class _SectionBody extends ConsumerWidget {
  const _SectionBody(this.status);

  /// Null for New episodes.
  final WatchStatus? status;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = this.status;
    if (status == null) return const NewEpisodesPanel();
    final entries = [
      for (final e in ref.watch(watchListsProvider))
        if (e.status == status) e,
    ];
    final filter = ref.watch(listFilterProvider);
    final shown = filter.apply(
      entries,
      filter.sort == ListSort.watched
          ? ref.watch(lastWatchedProvider)
          : const {},
    );
    return SliverMainAxisGroup(
      slivers: [
        if (status == WatchStatus.watching)
          SliverToBoxAdapter(
            child: LayoutBuilder(
              // Sized like Home's, so the cards read the same in both.
              builder: (context, box) => HomeLayout(
                layout: LayoutSize(Size(box.maxWidth, 0)),
                textScaler: MediaQuery.textScalerOf(context),
                child: const Padding(
                  padding: EdgeInsets.only(bottom: Space.s24),
                  child: ContinueWatchingShelf(
                    gutter: 0,
                    top: 0,
                    editable: true,
                  ),
                ),
              ),
            ),
          ),
        if (entries.length >= ListFilterBar.worthwhile ||
            (entries.isNotEmpty && filter.narrows))
          const SliverToBoxAdapter(child: ListFilterBar()),
        if (entries.isNotEmpty && shown.isEmpty)
          const SliverToBoxAdapter(child: NoListMatches())
        else
          ListGrid(status: status, entries: shown),
      ],
    );
  }
}
