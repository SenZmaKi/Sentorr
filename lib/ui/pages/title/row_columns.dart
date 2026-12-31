import 'package:flutter/material.dart';

import '../../components/remote/remote.dart';
import '../../shared/layout/adaptive.dart';
import '../../shared/theme/theme.dart';
import 'row_focus.dart';

/// Divided rows of episodes or movies, in two columns where both keep a
/// comfortable reading width. With a TV remote, one column ([RowFocus]).
class RowColumns extends StatelessWidget {
  const RowColumns({
    super.key,
    required this.ids,
    this.entry,
    required this.rows,
    this.footer,
  });

  /// What tells the rows apart, in order.
  final List<String> ids;

  /// The row a remote starts on; the first otherwise.
  final String? entry;

  /// The rows, given whether the space is compact.
  final List<Widget> Function(bool compact) rows;

  /// Beneath the rows, e.g. a way to load more.
  final Widget? footer;

  /// Narrowest a column gets before the list drops one: a still, two lines
  /// of synopsis and the download action side by side.
  static const _minWidth = 480.0;

  @override
  Widget build(BuildContext context) => context.input == InputMode.remote
      ? RowFocus(ids: ids, entry: entry, child: _rows(remote: true))
      : _rows(remote: false);

  Widget _rows({required bool remote}) => LayoutBuilder(
    builder: (context, box) {
      // As many columns as fit rows of a comfortable reading width.
      final columns = remote
          ? 1
          : ((box.maxWidth + Space.s16) / (_minWidth + Space.s16))
                .floor()
                .clamp(1, 2);
      var rows = this.rows(LayoutSize(box.biggest).compact);
      if (remote) {
        rows = [
          for (final (i, row) in rows.indexed)
            FocusItem(key: ValueKey(ids[i]), index: i, id: ids[i], child: row),
        ];
      }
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
