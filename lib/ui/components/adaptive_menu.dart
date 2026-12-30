import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../shared/layout/adaptive.dart';
import '../shared/theme/theme.dart';
import 'adaptive_sheet.dart';
import 'buttons.dart';
import 'hover_preview.dart';
import 'interactive.dart';
import 'menu.dart';

/// Opens and closes an [AdaptiveMenu], whichever form it takes.
abstract interface class AdaptiveMenuController {
  bool get isOpen;
  void open();
  void close();
}

/// A menu of [entries] opened from the control [builder] draws. With a
/// pointer, or wherever there is room, it floats beside its control; on a
/// touch phone it rises as a bottom sheet list with full-height rows (and
/// Done when choices stay open). Entries follow [MenuAction]: toggles keep
/// the menu open unless they say otherwise.
class AdaptiveMenu extends StatefulWidget {
  const AdaptiveMenu({
    super.key,
    required this.entries,
    required this.builder,
    this.minWidth = 200,
    this.matchAnchorWidth = false,
    this.title,
  });

  final List<MenuAction> entries;
  final Widget Function(BuildContext context, AdaptiveMenuController menu)
  builder;

  /// The floating menu's least width.
  final double minWidth;

  /// The floating menu is at least as wide as its control, as a select's.
  final bool matchAnchorWidth;

  /// Heads the bottom sheet, saying what is being chosen.
  final String? title;

  /// Whether menus open as modal sheets/dialogs here: touch on a phone, or
  /// TV remotes (where popup overlays close on directional focus traversal).
  static bool asSheet(BuildContext context) =>
      (context.input.isTouch && context.screen.compact) ||
      context.input == InputMode.remote;

  @override
  State<AdaptiveMenu> createState() => _AdaptiveMenuState();
}

class _AdaptiveMenuState extends State<AdaptiveMenu>
    implements AdaptiveMenuController {
  final _anchor = MenuController();

  /// The latest entries, so an open sheet shows toggles as they change.
  late final _entries = ValueNotifier(widget.entries);
  bool _sheetOpen = false;

  @override
  void didUpdateWidget(AdaptiveMenu old) {
    super.didUpdateWidget(old);
    // Not during build: the sheet listening is another route.
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (mounted) _entries.value = widget.entries;
    });
  }

  @override
  void dispose() {
    _entries.dispose();
    super.dispose();
  }

  @override
  bool get isOpen => _sheetOpen || _anchor.isOpen;

  @override
  void open() {
    if (isOpen) return;
    if (!AdaptiveMenu.asSheet(context)) return _anchor.open();
    setState(() => _sheetOpen = true);
    showAdaptiveSheet<void>(
      context,
      builder: (context) => _SheetMenu(title: widget.title, entries: _entries),
    ).whenComplete(() {
      if (mounted) setState(() => _sheetOpen = false);
    });
  }

  @override
  void close() {
    if (_sheetOpen) {
      Navigator.of(context, rootNavigator: true).maybePop();
    } else {
      _anchor.close();
    }
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => MenuAnchor(
      controller: _anchor,
      onOpen: () => HoverPreview.keepOpen(context, true),
      onClose: () => HoverPreview.keepOpen(context, false),
      alignmentOffset: const Offset(-menuBleed, Space.s4 - menuBleed),
      style: menuAnchorStyle,
      menuChildren: [
        Padding(
          padding: const EdgeInsets.all(menuBleed),
          child: MenuPanel(
            minWidth: widget.matchAnchorWidth && box.hasBoundedWidth
                ? box.maxWidth
                : widget.minWidth,
            children: [
              for (final a in widget.entries)
                MenuOption(
                  label: a.label,
                  icon: a.icon,
                  checked: a.checked,
                  destructive: a.destructive,
                  closeOnActivate: !a.staysOpen,
                  onPressed: a.onPressed,
                ),
            ],
          ),
        ),
      ],
      builder: (context, _, _) => widget.builder(context, this),
    ),
  );
}

/// The menu as a sheet: a scrolling list of touch-height rows. Commands
/// close the sheet before they run, so a confirmation they open stays.
class _SheetMenu extends StatelessWidget {
  const _SheetMenu({required this.title, required this.entries});

  final String? title;
  final ValueNotifier<List<MenuAction>> entries;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: entries,
    builder: (context, entries, _) {
      final checkedIndex = entries.indexWhere((a) => a.checked == true);
      final initialFocus = checkedIndex >= 0 ? checkedIndex : 0;
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null)
            Padding(
              padding: const EdgeInsets.only(bottom: Space.s8),
              child: Text(
                title!,
                style: context.type.subtitle.copyWith(
                  color: context.colors.foreground,
                ),
              ),
            ),
          Flexible(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (i, a) in entries.indexed)
                    _SheetOption(
                      action: a,
                      autofocus: i == initialFocus,
                      onSelect: () {
                        if (a.staysOpen) return a.onPressed();
                        Navigator.of(context).pop();
                        a.onPressed();
                      },
                    ),
                ],
              ),
            ),
          ),
          if (entries.any((a) => a.staysOpen)) ...[
            const SizedBox(height: Space.s16),
            SButton.primary(
              label: 'Done',
              onPressed: () => Navigator.of(context).pop(),
            ),
          ],
        ],
      );
    },
  );
}

class _SheetOption extends StatelessWidget {
  const _SheetOption({
    required this.action,
    required this.autofocus,
    required this.onSelect,
  });

  final MenuAction action;
  final bool autofocus;
  final VoidCallback onSelect;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final fg = action.destructive ? c.error : c.foreground;
    final selected = action.checked ?? false;
    return Interactive(
      autofocus: autofocus,
      selected: action.checked,
      borderRadius: Radii.control,
      semanticLabel: action.label,
      onTap: onSelect,
      builder: (context, s) => ConstrainedBox(
        constraints: const BoxConstraints(minHeight: ControlHeights.touch),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: s.pressed
                ? (action.destructive ? c.errorSurface : c.statePressed)
                : s.hovered
                ? (action.destructive ? c.errorSurface : c.stateHover)
                : selected && action.icon == null
                ? c.selection
                : c.stateHover.clear,
            borderRadius: BorderRadius.circular(Radii.control),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.s12),
            child: Row(
              children: [
                SizedBox.square(
                  dimension: IconSizes.metadata,
                  child: selected || action.icon != null
                      ? Icon(
                          selected ? Icons.check_rounded : action.icon,
                          size: IconSizes.metadata,
                          color: fg,
                        )
                      : null,
                ),
                const SizedBox(width: Space.s12),
                Expanded(
                  child: Text(
                    action.label,
                    style: context.type.bodySmall.copyWith(color: fg),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
