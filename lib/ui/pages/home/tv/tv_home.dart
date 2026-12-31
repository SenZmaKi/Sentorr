import 'package:flutter/material.dart';

import '../../../components/remote/focus_reveal.dart';
import '../../../components/remote/focus_targets.dart';
import 'billboard.dart';

/// Home on a television: a billboard that stays put and describes what is
/// focused, with the page's [rows] scrolling beneath its words.
class TvHome extends StatelessWidget {
  const TvHome({super.key, required this.rows});

  final Widget rows;

  /// A row that arrived above mid-scroll may leave the focused one out of
  /// view: goes on to it.
  bool _onScrollEnd(ScrollEndNotification end) {
    final list = end.context;
    if (end.depth != 0 || list == null) return false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final node = FocusManager.instance.primaryFocus;
      final context = node?.context;
      if (node == null || context == null || !context.mounted) return;
      if (node is FocusScopeNode || !list.mounted) return;
      final rows = context.findAncestorWidgetOfExactType<TvHome>();
      if (rows != this) return;
      final view = layoutRect(list), at = focusRect(node);
      if (at.top < view.top - 1 || at.bottom > view.bottom + 1) {
        revealFocused(context);
      }
    });
    return false;
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => Stack(
      children: [
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: (box.maxWidth * 9 / 16).clamp(0, box.maxHeight * 0.8),
          child: const BillboardBackdrop(),
        ),
        Column(
          children: [
            const BillboardCopy(),
            Expanded(
              child: NotificationListener<ScrollEndNotification>(
                onNotification: _onScrollEnd,
                child: rows,
              ),
            ),
          ],
        ),
      ],
    ),
  );
}
