import 'package:flutter/material.dart';

import '../../components/adaptive_sheet.dart';
import '../../components/buttons.dart';
import '../../components/dialog_actions.dart';
import '../../shared/theme/theme.dart';
import 'shortcut_keyboard.dart';
import 'shortcut_map.dart';
import 'shortcut_highlight.dart';

/// Shows the player's keyboard shortcuts on a keyboard, with a legend.
/// Those for playback [elsewhere] leave out what needs the picture.
Future<void> showPlayerShortcuts(
  BuildContext context, {
  bool elsewhere = false,
}) => showAdaptiveSheet(
  context,
  maxWidth: 840,
  builder: (context) =>
      _ShortcutsBody(elsewhere ? ShortcutMap.elsewhere : ShortcutMap.here),
);

class _ShortcutsBody extends StatefulWidget {
  const _ShortcutsBody(this.map);

  final ShortcutMap map;

  @override
  State<_ShortcutsBody> createState() => _ShortcutsBodyState();
}

class _ShortcutsBodyState extends State<_ShortcutsBody> {
  final _lit = LitShortcuts(const {});

  @override
  void dispose() {
    _lit.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        'Keyboard shortcuts',
        style: context.type.title.copyWith(color: context.colors.foreground),
      ),
      const SizedBox(height: Space.s16),
      Flexible(
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ShortcutKeyboard(map: widget.map, lit: _lit),
              const SizedBox(height: Space.s24),
              _Legend(groups: widget.map.groups, lit: _lit),
            ],
          ),
        ),
      ),
      const SizedBox(height: Space.s16),
      DialogActions(
        children: [
          SButton.primary(
            label: 'Done',
            onPressed: () => Navigator.pop(context),
          ),
        ],
      ),
    ],
  );
}

/// The groups side by side when there is room, else stacked.
class _Legend extends StatelessWidget {
  const _Legend({required this.groups, required this.lit});

  final List<(String, List<PlayerShortcut>)> groups;
  final LitShortcuts lit;

  @override
  Widget build(BuildContext context) => MouseRegion(
    // Rows only light on enter, so moving between them never blinks.
    onExit: (_) => lit.value = const {},
    child: LayoutBuilder(
      builder: (context, box) {
        final groups = [
          for (final (title, shortcuts) in this.groups)
            _Group(title: title, shortcuts: shortcuts, lit: lit),
        ];
        if (box.maxWidth < 600) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: groups,
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (i, g) in groups.indexed) ...[
              if (i > 0) const SizedBox(width: Space.s24),
              Expanded(child: g),
            ],
          ],
        );
      },
    ),
  );
}

class _Group extends StatelessWidget {
  const _Group({
    required this.title,
    required this.shortcuts,
    required this.lit,
  });

  final String title;
  final List<PlayerShortcut> shortcuts;
  final LitShortcuts lit;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: Space.s16),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          title,
          style: context.type.caption.copyWith(
            color: context.colors.foregroundMuted,
          ),
        ),
        const SizedBox(height: Space.s4),
        for (final s in shortcuts) _Row(shortcut: s, lit: lit),
      ],
    ),
  );
}

/// A command and its keys; hovering it lights them on the keyboard.
class _Row extends StatelessWidget {
  const _Row({required this.shortcut, required this.lit});

  final PlayerShortcut shortcut;
  final LitShortcuts lit;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return MouseRegion(
      onEnter: (_) => lit.value = {shortcut},
      child: ValueListenableBuilder(
        valueListenable: lit,
        builder: (context, shown, _) {
          final on = shown.contains(shortcut);
          return ShortcutHighlight(
            on: on,
            builder: (context, progress) => Container(
              padding: const EdgeInsets.symmetric(
                horizontal: Space.s8,
                vertical: Space.s4,
              ),
              decoration: BoxDecoration(
                color: Color.lerp(c.stateHover.clear, c.stateHover, progress),
                borderRadius: BorderRadius.circular(Radii.control),
              ),
              child: Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: Text(
                      shortcut.action,
                      style: context.type.bodySmall.copyWith(
                        color: Color.lerp(
                          c.foregroundSecondary,
                          c.foreground,
                          progress,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: Space.s8),
                  // Caps wrap under each other rather than squeeze the action.
                  Flexible(
                    flex: 2,
                    child: Wrap(
                      alignment: WrapAlignment.end,
                      spacing: Space.s4,
                      runSpacing: Space.s4,
                      children: [
                        for (final key in shortcut.caps)
                          _KeyCap(key, progress: progress),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// A key written inline as a recessed cap, lit like the keyboard's when
/// its command is.
class _KeyCap extends StatelessWidget {
  const _KeyCap(this.label, {required this.progress});

  final String label;
  final double progress;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final ink = Color.lerp(c.foreground, c.onAction, progress)!;
    // Fill and ink follow the row's single animation.
    return Container(
      constraints: const BoxConstraints(minWidth: Space.s24 + Space.s4),
      padding: const EdgeInsets.symmetric(
        horizontal: Space.s8,
        vertical: Space.s2,
      ),
      decoration: BoxDecoration(
        color: Color.lerp(
          context.depth.of(SurfaceDepth.inset).fill,
          c.action,
          progress,
        ),
        borderRadius: BorderRadius.circular(Radii.chip),
        border: Border.all(
          color: Color.lerp(c.borderSubtle, c.action, progress)!,
        ),
      ),
      child: switch (capIcons[label]) {
        final icon? => Icon(icon, size: IconSizes.control, color: ink),
        null => Text(
          label,
          textAlign: TextAlign.center,
          style: context.type.label.copyWith(color: ink),
        ),
      },
    );
  }
}
