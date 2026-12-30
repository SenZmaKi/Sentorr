import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../shared/theme/theme.dart';
import '../buttons.dart';
import '../inert.dart';
import 'selection.dart';

/// How a row takes part in its surface's selection.
class ItemSelection {
  const ItemSelection._(this._controller, this._id);
  final SelectionController? _controller;
  final String? _id;

  /// Taps select on this surface now.
  bool get selecting => _controller?.active ?? false;

  /// This row can be selected; others are out of reach while selecting.
  bool get selectable => _controller?.selectable(_id) ?? false;
  bool get selected => _controller?.selected.contains(_id) ?? false;

  /// What a tap does: [open], unless selecting or a modifier is held.
  /// Shift selects a range, Cmd (Ctrl elsewhere than on a Mac) one more.
  VoidCallback? tap(VoidCallback? open) {
    final controller = _controller, id = _id;
    if (controller == null) return open;
    if (id == null || !selectable) return selecting ? null : open;
    if (open == null && !selecting) return null;
    return () {
      final keys = HardwareKeyboard.instance;
      if (keys.isShiftPressed) {
        controller.extend(id);
      } else if (selecting ||
          (defaultTargetPlatform == TargetPlatform.macOS
              ? keys.isMetaPressed
              : keys.isControlPressed)) {
        controller.toggle(id);
      } else {
        open?.call();
      }
    };
  }

  /// The row's own links and buttons, out of the way while selecting.
  Widget contents(Widget child) =>
      _controller == null ? child : Inert(inert: selecting, child: child);
}

/// A row that can be selected by [id]: by tap while selecting, a long press
/// on touch, or a click with a modifier. With no [id], or outside a surface
/// that selects, [builder] gets a selection that does nothing.
class SelectionItem extends StatelessWidget {
  const SelectionItem({super.key, required this.id, required this.builder});

  final String? id;
  final Widget Function(BuildContext context, ItemSelection selection) builder;

  @override
  Widget build(BuildContext context) {
    final controller = SelectionScope.maybeOf(context);
    final selection = ItemSelection._(controller, id);
    final child = builder(context, selection);
    if (controller == null || id == null) return child;
    return GestureDetector(
      supportedDevices: const {
        PointerDeviceKind.touch,
        PointerDeviceKind.stylus,
        PointerDeviceKind.invertedStylus,
      },
      onLongPress: selection.selectable
          ? () {
              HapticFeedback.selectionClick();
              controller.toggle(id!);
            }
          : null,
      child: child,
    );
  }
}

/// Whether a row is selected, over its artwork: a filled check, or an empty
/// ring for one that could be.
class SelectionMark extends StatelessWidget {
  const SelectionMark(this.selected, {super.key});

  final bool selected;

  @override
  Widget build(BuildContext context) => Container(
    width: IconSizes.navigation,
    height: IconSizes.navigation,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: selected ? OverlayColors.foreground : OverlayColors.scrim,
      border: Border.all(color: OverlayColors.foreground, width: Borders.focus),
    ),
    child: selected
        ? const Icon(
            Icons.check_rounded,
            size: IconSizes.metadata,
            color: OverlayColors.onForeground,
          )
        : null,
  );
}

/// The visible way into selecting, and out again; for every input. Gone
/// while there is nothing to select.
class SelectButton extends StatelessWidget {
  const SelectButton({super.key, this.labelled = false});

  /// With words, where there is room.
  final bool labelled;

  @override
  Widget build(BuildContext context) {
    final controller = SelectionScope.maybeOf(context);
    if (controller == null || controller.ids.isEmpty) {
      return const SizedBox.shrink();
    }
    final active = controller.active;
    void press() => active ? controller.clear() : controller.start();
    final icon = active ? Icons.close_rounded : Icons.checklist_rounded;
    return labelled
        ? SButton.ghost(
            label: active ? 'Done' : 'Select',
            icon: icon,
            onPressed: press,
          )
        : SIconButton(
            icon: icon,
            tooltip: active ? 'Stop selecting' : 'Select',
            selected: active,
            onPressed: press,
          );
  }
}
