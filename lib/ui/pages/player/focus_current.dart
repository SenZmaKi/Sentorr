import 'package:flutter/widgets.dart';

import '../../shared/layout/adaptive.dart';

/// Lays out what an [AnimatedSwitcher] crossfades. With a TV remote, what is
/// on its way out neither keeps focus nor takes it.
class FocusCurrent extends StatelessWidget {
  const FocusCurrent(
    this.current,
    this.previous, {
    super.key,
    this.alignment = Alignment.center,
  });

  final Widget? current;
  final List<Widget> previous;
  final AlignmentGeometry alignment;

  @override
  Widget build(BuildContext context) => Stack(
    alignment: alignment,
    children: [
      for (final child in [...previous, ?current])
        ExcludeFocus(
          key: child.key,
          excluding: child != current && context.input == InputMode.remote,
          child: child,
        ),
    ],
  );
}
