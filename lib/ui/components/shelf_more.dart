import 'package:flutter/material.dart';

import '../../titles/paged.dart';
import '../shared/theme/theme.dart';
import 'buttons.dart';

/// The last tile of a shelf with more to fetch: reaching it fetches the
/// next page behind [skeleton]; after a failure it offers to try again.
class ShelfMore extends StatefulWidget {
  const ShelfMore({
    super.key,
    required this.paged,
    required this.onMore,
    required this.skeleton,
  });

  final Paged<Object?> paged;
  final VoidCallback onMore;
  final Widget skeleton;

  @override
  State<ShelfMore> createState() => _ShelfMoreState();
}

class _ShelfMoreState extends State<ShelfMore> {
  @override
  void initState() {
    super.initState();
    _more();
  }

  @override
  void didUpdateWidget(ShelfMore old) {
    super.didUpdateWidget(old);
    _more();
  }

  void _more() {
    if (widget.paged.loadingMore || widget.paged.error != null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onMore();
    });
  }

  @override
  Widget build(BuildContext context) => widget.paged.error == null
      ? widget.skeleton
      : Align(
          alignment: Alignment.centerLeft,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SIconButton(
                icon: Icons.refresh,
                tooltip: "Couldn't load more. Try again",
                onPressed: widget.onMore,
              ),
              Text(
                'Try again',
                style: context.type.caption.copyWith(
                  color: context.colors.foregroundSecondary,
                ),
              ),
            ],
          ),
        );
}
