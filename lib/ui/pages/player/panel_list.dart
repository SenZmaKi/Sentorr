import 'package:flutter/material.dart';

import '../../components/remote/remote.dart';
import '../../shared/layout/adaptive.dart';

/// A panel's scrolling rows. With a TV remote they are all built, so it can
/// open on the one playing however far down that is, and a focused row's ring
/// is not cut off at the sides.
class PanelList extends StatelessWidget {
  const PanelList({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => context.input == InputMode.remote
      ? FocusScroll(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          ),
        )
      : ListView(children: children);
}
