import 'package:flutter/material.dart';

import '../shared/layout/adaptive.dart';
import '../shared/theme/theme.dart';
import 'adaptive_sheet.dart';
import 'dialog_scroll.dart';
import 'preview_host.dart';
import 'remote/remote.dart';

/// The path to a [HoverPreview] without a mouse: the same preview card,
/// opened by holding the tile, presented the way [showAdaptiveSheet] presents for the
/// window (rising from the bottom on compact, centred from medium). The
/// card is already a floating surface, so it is shown bare rather than
/// framed again. Like the hover card, an action taken in it closes it
/// ([PreviewHost]).
Future<void> showPreviewSheet(
  BuildContext context, {
  required WidgetBuilder preview,
  double maxWidth = 400,
}) {
  final style = SheetStyle.of(context.screen);
  Widget content(BuildContext sheet) {
    final route = ModalRoute.of(sheet);
    final navigator = Navigator.of(sheet);
    return PreviewHost(
      onDone: () {
        if (route != null && route.isActive) navigator.removeRoute(route);
      },
      child: _PreviewFrame(
        bottom: style == SheetStyle.bottom,
        maxWidth: maxWidth,
        child: PageFocus(autofocus: true, child: Builder(builder: preview)),
      ),
    );
  }

  if (style == SheetStyle.bottom) {
    return showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      elevation: 0,
      barrierColor: OverlayColors.scrim,
      builder: content,
    );
  }
  return showDialog<void>(
    context: context,
    barrierColor: OverlayColors.scrim,
    builder: (context) => Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: context.clearOfEdges(Space.s16),
      child: content(context),
    ),
  );
}

/// Keeps the card within the window, clear of system bars and the
/// keyboard, scrolling if it is taller than the room left.
class _PreviewFrame extends StatelessWidget {
  const _PreviewFrame({
    required this.bottom,
    required this.maxWidth,
    required this.child,
  });

  final bool bottom;
  final double maxWidth;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final card = ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: ScrollConfiguration(
        behavior: const DialogScrollBehavior(),
        child: FocusScroll(child: child),
      ),
    );
    if (!bottom) return SafeArea(child: card);
    final media = MediaQuery.of(context);
    return SafeArea(
      minimum: const EdgeInsets.all(Space.s8),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: media.size.height - media.padding.vertical - Space.s48,
        ),
        child: Center(heightFactor: 1, child: card),
      ),
    );
  }
}
