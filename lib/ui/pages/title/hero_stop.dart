import 'package:flutter/material.dart';

import '../../components/remote/remote.dart';

/// A page's hero as one stop for a TV remote: the page scrolls to the whole
/// of it rather than to the button focused, which would cut off its title.
class HeroStop extends StatelessWidget {
  const HeroStop({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) =>
      FocusGroup.row(itemCount: 1, child: FocusItem(index: 0, child: child));
}
