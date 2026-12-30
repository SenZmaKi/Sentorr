import 'package:flutter/material.dart';

import '../../shared/layout/adaptive.dart';
import '../../shared/theme/theme.dart';

/// Divided rows of episodes or movies, in two columns where both keep a
/// comfortable reading width.
class RowColumns extends StatelessWidget {
  const RowColumns({super.key, required this.rows, this.footer});

  /// The rows, given whether the space is compact.
  final List<Widget> Function(bool compact) rows;

  /// Beneath the rows, e.g. a way to load more.
  final Widget? footer;

  /// Narrowest a column gets before the list drops one: a still, two lines
  /// of synopsis and the download action side by side.
  static const _minWidth = 480.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      // As many columns as fit rows of a comfortable reading width.
      final columns = ((box.maxWidth + Space.s16) / (_minWidth + Space.s16))
          .floor()
          .clamp(1, 2);
      final rows = this.rows(LayoutSize(box.biggest).compact);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < rows.length; i += columns) ...[
            if (i > 0) const Divider(),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: Space.s16,
              children: [
                for (var j = i; j < i + columns; j++)
                  Expanded(child: j < rows.length ? rows[j] : const SizedBox()),
              ],
            ),
          ],
          if (footer case final footer?)
            Padding(
              padding: const EdgeInsets.only(top: Space.s16),
              child: footer,
            ),
        ],
      );
    },
  );
}
