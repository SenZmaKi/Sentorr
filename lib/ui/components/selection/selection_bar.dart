import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/theme/theme.dart';
import '../buttons.dart';
import '../surface.dart';
import 'selection.dart';

/// How many are selected and what can be done with them all. Its actions
/// come first, so focus arriving from the rows lands on one; they wrap
/// rather than hide on a narrow window.
class SelectionBar extends ConsumerStatefulWidget {
  const SelectionBar({super.key});

  @override
  ConsumerState<SelectionBar> createState() => _SelectionBarState();
}

class _SelectionBarState extends ConsumerState<SelectionBar> {
  bool _running = false;

  Future<void> _run(
    SelectionController controller,
    SelectionAction action,
  ) async {
    if (_running) return;
    setState(() => _running = true);
    var done = false;
    try {
      done = await action.run(context);
    } finally {
      if (mounted) {
        setState(() => _running = false);
        if (done) controller.clear();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final selection = SelectionScope.maybeOf(context)!;
    final picked = selection.selected;
    final actions = picked.isEmpty
        ? const <SelectionAction>[]
        : selection.actions?.call(ref, picked) ?? const <SelectionAction>[];
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.all(Space.s8),
      child: DepthBox(
        style: context.depth.of(SurfaceDepth.raised),
        radius: Radii.card,
        border: Border.all(color: c.borderStrong),
        padding: const EdgeInsets.symmetric(
          horizontal: Space.s12,
          vertical: Space.s4,
        ),
        child: Wrap(
          spacing: Space.s8,
          runSpacing: Space.s4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Semantics(
              liveRegion: true,
              child: Text(
                picked.isEmpty
                    ? 'Nothing selected'
                    : '${picked.length} selected',
                style: context.type.label.copyWith(color: c.foreground),
              ),
            ),
            for (final a in actions)
              a.destructive
                  ? SButton.destructive(
                      label: a.label,
                      icon: a.icon,
                      onPressed: _running ? null : () => _run(selection, a),
                    )
                  : SButton.ghost(
                      label: a.label,
                      icon: a.icon,
                      onPressed: _running ? null : () => _run(selection, a),
                    ),
            SButton.ghost(
              label: selection.all ? 'Select none' : 'Select all',
              icon: selection.all
                  ? Icons.deselect_rounded
                  : Icons.select_all_rounded,
              onPressed: selection.toggleAll,
            ),
            SIconButton(
              icon: Icons.close_rounded,
              tooltip: 'Stop selecting',
              onPressed: selection.clear,
            ),
          ],
        ),
      ),
    );
  }
}
