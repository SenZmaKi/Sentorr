import 'package:flutter/material.dart';

import '../../components/focus_frame.dart';
import '../../shared/layout/adaptive.dart';
import '../../shared/theme/theme.dart';

/// A passage of text a TV remote stops on, so that the page scrolls to it.
class ReadingStop extends StatefulWidget {
  const ReadingStop({super.key, required this.child});

  final Widget child;

  @override
  State<ReadingStop> createState() => _ReadingStopState();
}

class _ReadingStopState extends State<ReadingStop> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) => context.input != InputMode.remote
      ? widget.child
      : Focus(
          onFocusChange: (focused) => setState(() => _focused = focused),
          child: FocusFrame(
            focused: _focused,
            radius: Radii.card,
            child: widget.child,
          ),
        );
}
