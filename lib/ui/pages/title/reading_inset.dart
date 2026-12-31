import 'package:flutter/material.dart';

import '../../shared/layout/adaptive.dart';
import '../../shared/theme/theme.dart';

/// Keeps text read with a TV remote clear of the focus drawn around it.
class ReadingInset extends StatelessWidget {
  const ReadingInset({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => context.input == InputMode.remote
      ? Padding(padding: const EdgeInsets.all(Space.s12), child: child)
      : child;
}
