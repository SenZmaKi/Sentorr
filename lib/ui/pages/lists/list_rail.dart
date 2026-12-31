import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../components/interactive.dart';
import '../../components/motion.dart';
import '../../components/remote/remote.dart';
import '../../components/surface.dart';
import '../../shared/layout/adaptive.dart';
import '../../shared/theme/theme.dart';
import 'list_sections.dart';

/// The lists down a narrow column, like a library, then New episodes
/// apart from them since it configures rather than lists. One raised pill
/// glides between items to mark the selection.
class ListRail extends ConsumerWidget {
  const ListRail({super.key, this.group});

  /// Goes on its [FocusGroup].
  final Key? group;

  /// Matches the Settings sidebar on wide windows.
  static const width = 240.0;

  static const _divider = Space.s8 * 2 + 1;

  /// Where [s] sits in the column below, for the pill to glide to.
  static double _top(ListsSection s, double item) {
    final step = item + Space.s4;
    final lists = ListsSection.values.where((s) => s.status != null).length;
    return s.status != null
        ? s.index * step
        : lists * step + _divider + Space.s4;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(listsSectionProvider);
    final tallies = ref.watch(sectionTallyProvider);
    final height = context.input == InputMode.remote
        ? context.density.control
        : 40.0;
    Widget item(ListsSection s) => FocusItem(
      index: s.index,
      child: InitialFocus(
        enabled: s == current,
        child: _RailItem(
          section: s,
          tally: tallies[s],
          height: height,
          selected: s == current,
          onTap: () => ref.read(listsSectionProvider.notifier).pick(s),
        ),
      ),
    );
    final column = Column(
      spacing: Space.s4,
      children: [
        for (final s in ListsSection.values)
          if (s.status != null) item(s),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: Space.s8),
          child: Divider(
            height: 1,
            thickness: 1,
            color: context.colors.borderSubtle,
          ),
        ),
        item(ListsSection.newEpisodes),
      ],
    );
    return Stack(
      children: [
        AnimatedPositioned(
          duration: reduceMotion(context) ? Duration.zero : Motion.reveal,
          curve: Motion.change,
          top: _top(current, height),
          left: 0,
          right: 0,
          height: height,
          child: DepthBox(
            style: context.depth.of(SurfaceDepth.raised),
            radius: Radii.control,
          ),
        ),
        FocusGroup.column(
          key: group,
          itemCount: ListsSection.values.length,
          entry: current.index,
          child: column,
        ),
      ],
    );
  }
}

class _RailItem extends StatelessWidget {
  const _RailItem({
    required this.section,
    required this.tally,
    required this.height,
    required this.selected,
    required this.onTap,
  });

  final ListsSection section;
  final String? tally;
  final double height;
  final bool selected;
  final VoidCallback onTap;

  String? get _spoken => switch (tally) {
    '?' => 'could not be checked',
    '…' => 'checking',
    _ => tally,
  };

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final raised = context.depth.of(SurfaceDepth.raised);
    return Interactive(
      onTap: onTap,
      selected: selected,
      semanticLabel: [section.label, ?_spoken].join(', '),
      borderRadius: Radii.control,
      builder: (context, s) {
        final fg = selected || s.hovered ? c.foreground : c.foregroundSecondary;
        // The rail's pill raises the selected item.
        return DepthBox(
          style: DepthStyle(
            fill: !selected && s.hovered ? c.stateHover : raised.fill.clear,
          ),
          radius: Radii.control,
          height: height,
          padding: const EdgeInsets.symmetric(horizontal: Space.s12),
          child: Row(
            children: [
              Icon(section.icon, size: IconSizes.control, color: fg),
              const SizedBox(width: Space.s12),
              Expanded(
                child: Text(
                  section.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.type.label.copyWith(color: fg),
                ),
              ),
              if (tally != null)
                Text(
                  tally!,
                  style: context.type.technical.copyWith(
                    color: c.foregroundMuted,
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
