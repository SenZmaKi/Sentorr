import 'package:flutter/material.dart';

import '../../../shared/theme/theme.dart';

/// Room the thread takes beside the rows.
const historyThreadWidth = 24.0;

/// The line joining one row to the next, fading out after the last.
class HistoryThread extends StatelessWidget {
  const HistoryThread({super.key, required this.last});

  final bool last;

  @override
  Widget build(BuildContext context) {
    final color = context.colors.borderStrong;
    return Center(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [color, last ? color.clear : color],
          ),
        ),
        child: const SizedBox(width: 1, height: double.infinity),
      ),
    );
  }
}

/// Where a row sits on the thread, marked as on the strip: solid when seen
/// through, hollow when left partway.
class HistoryKnot extends StatelessWidget {
  const HistoryKnot({super.key, required this.seen, this.small = false});

  final bool seen, small;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final size = small ? 7.0 : 9.0;
    return Center(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: seen ? c.foreground : c.surface,
          border: seen
              ? null
              : Border.all(color: c.foregroundSecondary, width: 1.5),
        ),
      ),
    );
  }
}
