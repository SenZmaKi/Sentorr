import 'package:flutter/widgets.dart';

import '../shared/theme/theme.dart';

/// What a shelf's header offers, after its last tile and level with the
/// tiles' artwork, where a TV remote gets to it.
class ShelfEnd extends StatelessWidget {
  const ShelfEnd({
    super.key,
    required this.height,
    required this.maxWidth,
    this.link,
    this.action,
  });

  /// Of the tiles' artwork.
  final double height;
  final double maxWidth;
  final Widget? link, action;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topLeft,
    widthFactor: 1,
    child: SizedBox(
      height: height,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: Space.s8,
          children: [?link, ?action],
        ),
      ),
    ),
  );
}
