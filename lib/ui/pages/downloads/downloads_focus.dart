import 'package:flutter/widgets.dart';

import '../../components/remote/remote.dart';

/// Hands out places in a tab's [DownloadsColumn] as its sections are built
/// from the top, so a TV remote steps through headings and rows alike.
class FocusPlaces {
  int _next = 0;
  int get count => _next;

  /// The first of [n] places, for a section that numbers its own.
  int take(int n) {
    final first = _next;
    _next += n;
    return first;
  }

  /// [child] in the next place. [id] is what focus follows it by.
  Widget place(Object id, Widget child) =>
      FocusItem(key: ValueKey(id), index: take(1), id: id, child: child);
}

/// A tab's sections: a TV remote starts on the first thing to press, stays
/// on the same download however the list changes, and goes to its neighbour
/// when it leaves.
class DownloadsColumn extends StatelessWidget {
  const DownloadsColumn({
    super.key,
    required this.places,
    required this.children,
  });

  /// What [children] took their places from.
  final FocusPlaces places;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => InitialFocus(
    child: FocusGroup.column(
      itemCount: places.count,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    ),
  );
}
