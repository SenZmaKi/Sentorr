import 'package:flutter/widgets.dart';

import '../../components/remote/remote.dart';
import '../../shared/layout/adaptive.dart';
import '../../shared/theme/theme.dart';

/// Chips and an action for them all. They wrap, except with a TV remote:
/// one scrolling line there, so the results are never several presses
/// further down, and focus goes to a neighbour when a chip is removed.
class ChipLine extends StatelessWidget {
  const ChipLine({
    super.key,
    this.leading,
    required this.chips,
    required this.action,
  });

  final Widget? leading;

  /// By what tells each apart.
  final Map<String, Widget> chips;
  final Widget action;

  @override
  Widget build(BuildContext context) {
    if (context.input != InputMode.remote) {
      return Wrap(
        spacing: Space.s8,
        runSpacing: Space.s4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [?leading, ...chips.values, action],
      );
    }
    return FocusGroup.row(
      itemCount: chips.length + 1,
      trailing: true,
      entry: 0,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.none,
        child: Row(
          spacing: Space.s8,
          children: [
            ?leading,
            for (final (i, MapEntry(:key, :value)) in chips.entries.indexed)
              FocusItem(key: ValueKey(key), index: i, id: key, child: value),
            FocusItem(
              key: const ValueKey(ChipLine),
              index: chips.length,
              id: ChipLine,
              child: action,
            ),
          ],
        ),
      ),
    );
  }
}
