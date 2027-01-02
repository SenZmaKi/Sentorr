import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../lists/models.dart';
import '../../../lists/notifier.dart';
import '../../components/content_column.dart';
import '../../components/motion.dart';
import '../../components/selection/selection_host.dart';
import '../../shared/layout/adaptive.dart';
import '../../shared/theme/theme.dart';
import '../home/home_layout.dart';
import '../home/continue_shelf.dart';
import 'history/history_panel.dart';
import 'list_filter.dart';
import 'list_grid.dart';
import 'list_panes.dart';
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
        // The list scrolls to the panel's edges on a television, leaving
        // room for what focus draws around its tiles.
        final remote = context.input == InputMode.remote;
        return Padding(
          padding: EdgeInsets.fromLTRB(
            insets.gutter,
            remote ? 0 : insets.gutter,
            remote ? 0 : insets.gutter,
            0,
          ),
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: _maxWidth),
              child: ListPanes(
                railWidth: rail,
                railTop: remote ? insets.gutter : 0,
                gap: remote ? 0 : gap,
                section: _Section(
                  padding: remote
                      ? EdgeInsets.fromLTRB(
                          insets.gutter,
                          insets.gutter,
                          insets.gutter,
                          Space.s48,
                        )
                      : const EdgeInsets.only(bottom: Space.s24),
                ),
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
    final scroll = CustomScrollView(
      // Each section returns to where it was left.
      key: PageStorageKey(section),
      slivers: [
        SliverPadding(
          padding: EdgeInsets.only(top: padding.top, bottom: padding.bottom),
          sliver: _SectionBody(section, side: padding.left),
        ),
      ],
    );
    return AnimatedSwitcher(
      duration: reduceMotion(context) ? Duration.zero : Motion.panel,
      switchInCurve: Motion.enter,
      switchOutCurve: Motion.change,
      layoutBuilder: (current, previous) => Stack(
        fit: StackFit.expand,
        children: [
          // One fading out must not keep or catch a remote's focus.
          for (final section in [...previous, ?current])
            ExcludeFocus(
              key: section.key,
              excluding:
                  section != current && context.input == InputMode.remote,
              child: section,
            ),
        ],
      ),
      // Each visit to a section is fresh, so its entrance plays again.
      child: RevealMemory(
        key: ValueKey(section),
        child: section == ListsSection.history
            ? SelectionHost(child: scroll)
            : scroll,
      ),
    );
  }
}

class _SectionBody extends ConsumerWidget {
  const _SectionBody(this.section, {required this.side});

  final ListsSection section;
  final double side;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = section.status;
    SliverPadding inset(Widget sliver) => SliverPadding(
      padding: EdgeInsets.symmetric(horizontal: side),
      sliver: sliver,
    );
    // The row's own gutter keeps it from clipping its first tile.
    final gutter = context.input == InputMode.remote ? side : 0.0;
    if (status == null) {
      return inset(
        section == ListsSection.history
            ? const HistoryPanel()
            : const NewEpisodesPanel(),
      );
    }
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
          SliverPadding(
            padding: EdgeInsets.symmetric(horizontal: side - gutter),
            sliver: SliverToBoxAdapter(
              child: LayoutBuilder(
                // Sized like Home's, so the cards read the same in both.
                builder: (context, box) => HomeLayout(
                  layout: LayoutSize(Size(box.maxWidth, 0)),
                  textScaler: MediaQuery.textScalerOf(context),
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: Space.s24),
                    child: ContinueWatchingShelf(
                      gutter: gutter,
                      top: 0,
                      editable: true,
                    ),
                  ),
                ),
              ),
            ),
          ),
        if (entries.length >= ListFilterBar.worthwhile ||
            (entries.isNotEmpty && filter.narrows))
          inset(const SliverToBoxAdapter(child: ListFilterBar())),
        if (entries.isNotEmpty && shown.isEmpty)
          inset(const SliverToBoxAdapter(child: NoListMatches()))
        else
          inset(ListGrid(status: status, entries: shown)),
      ],
    );
  }
}
