import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../shared/layout/adaptive.dart';
import '../shared/theme/theme.dart';

/// Control labels name their keyboard shortcut in a trailing "(k)" or
/// "(Shift+N)". Touch has no keyboard to use it, so the suffix is dropped
/// there from both tooltip and spoken label.
String shortcutLabel(BuildContext context, String label) =>
    context.input == InputMode.pointer
    ? label
    : label.replaceFirst(_shortcutSuffix, '');

final _shortcutSuffix = RegExp(
  r'\s*\((?:(?:Shift|Ctrl|Alt|Cmd)\+)?[^\s()]{1,3}\)$',
);

/// Resolved interaction state handed to [Interactive.builder].
class InteractionState {
  const InteractionState({
    required this.hovered,
    required this.pressed,
    required this.focused,
    required this.enabled,
  });

  final bool hovered;
  final bool pressed;
  final bool focused;
  final bool enabled;
}

/// Shared hover/press/focus/keyboard behavior with a fitted focus highlight
/// that stays strictly within the component boundary so parent clips never
/// cut it off, and pulses slightly brighter on press/activation.
class Interactive extends StatefulWidget {
  const Interactive({
    super.key,
    required this.builder,
    this.onTap,
    this.borderRadius = Radii.control,
    this.semanticLabel,
    this.selected,
    this.button = true,
    this.focusColor,
    this.excludeChildSemantics = true,
    this.autofocus = false,
    this.focusNode,
    this.paintFocusHighlight = true,
    this.focusOutset = EdgeInsets.zero,
  });

  final Widget Function(BuildContext context, InteractionState state) builder;
  final VoidCallback? onTap;
  final double borderRadius;
  final String? semanticLabel;
  final bool? selected;
  final bool button;
  final bool autofocus;
  final FocusNode? focusNode;

  /// False when the builder renders its own fitted focus treatment (e.g. a
  /// solid light primary button).
  final bool paintFocusHighlight;

  /// Optional breathing room expanding the painted focus highlight around
  /// unpadded text links or media cards (where shelves/grids allocate bleed).
  final EdgeInsets focusOutset;

  /// Overlay contexts (player) supply their own focus role.
  final Color? focusColor;

  /// Keep nested independent controls accessible when a tile has links.
  final bool excludeChildSemantics;

  @override
  State<Interactive> createState() => _InteractiveState();
}

class _InteractiveState extends State<Interactive> {
  bool _hovered = false;
  bool _pressed = false;
  bool _keyPressed = false;
  bool _focused = false;
  Timer? _pressTimer;

  bool get _enabled => widget.onTap != null;

  @override
  void dispose() {
    _pressTimer?.cancel();
    super.dispose();
  }

  void _activate() {
    if (!_enabled) return;
    _pressTimer?.cancel();
    setState(() => _keyPressed = true);
    _pressTimer = Timer(const Duration(milliseconds: 140), () {
      if (mounted) setState(() => _keyPressed = false);
    });
    widget.onTap?.call();
  }

  @override
  Widget build(BuildContext context) {
    final activePress = _enabled && (_pressed || _keyPressed);
    final state = InteractionState(
      hovered: _enabled && _hovered,
      pressed: activePress,
      focused: _focused,
      enabled: _enabled,
    );
    final ring = widget.focusColor ?? context.colors.focus;
    return Semantics(
      button: widget.button,
      enabled: _enabled,
      selected: widget.selected,
      label: widget.semanticLabel,
      child: FocusableActionDetector(
        enabled: _enabled,
        autofocus: widget.autofocus,
        focusNode: widget.focusNode,
        mouseCursor: _enabled
            ? SystemMouseCursors.click
            : SystemMouseCursors.basic,
        onShowHoverHighlight: (v) => setState(() => _hovered = v),
        onShowFocusHighlight: (v) => setState(() => _focused = v),
        onFocusChange: (focused) {
          if (context.input == InputMode.remote) {
            setState(() => _focused = focused);
          }
          if (focused && context.input == InputMode.remote) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) {
                Scrollable.ensureVisible(
                  context,
                  alignment: 0.35,
                  duration: const Duration(milliseconds: 180),
                );
              }
            });
          }
        },
        shortcuts: const {
          SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
          SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
          SingleActivator(LogicalKeyboardKey.select): ActivateIntent(),
          SingleActivator(LogicalKeyboardKey.gameButtonA): ActivateIntent(),
        },
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              _activate();
              return null;
            },
          ),
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: _enabled ? (_) => setState(() => _pressed = true) : null,
          onTapUp: _enabled ? (_) => setState(() => _pressed = false) : null,
          onTapCancel: _enabled ? () => setState(() => _pressed = false) : null,
          onTap: widget.onTap,
          child: CustomPaint(
            foregroundPainter: widget.paintFocusHighlight
                ? FocusHighlightPainter(
                    visible: _focused,
                    pressed: activePress,
                    color: ring,
                    radius: widget.borderRadius,
                    outset: widget.focusOutset,
                  )
                : null,
            // A semantic label replaces the visual text so it isn't read twice.
            child: widget.semanticLabel == null || !widget.excludeChildSemantics
                ? widget.builder(context, state)
                : ExcludeSemantics(child: widget.builder(context, state)),
          ),
        ),
      ),
    );
  }
}

class FocusHighlightPainter extends CustomPainter {
  FocusHighlightPainter({
    required this.visible,
    required this.pressed,
    required this.color,
    required this.radius,
    this.outset = EdgeInsets.zero,
  });

  final bool visible;
  final bool pressed;
  final Color color;
  final double radius;
  final EdgeInsets outset;

  @override
  void paint(Canvas canvas, Size size) {
    if (!visible || size.isEmpty) return;
    final bounds = outset.inflateRect(Offset.zero & size);
    final extraRadius = (outset.horizontal + outset.vertical) / 4;
    final clampedRadius = (radius + extraRadius).clamp(
      0.0,
      bounds.shortestSide / 2,
    );
    final outer = RRect.fromRectAndRadius(
      bounds,
      Radius.circular(clampedRadius),
    );
    canvas.drawRRect(
      outer,
      Paint()
        ..style = PaintingStyle.fill
        ..color = color.withValues(alpha: pressed ? 0.32 : 0.20),
    );
    const stroke = 1.25;
    if (bounds.shortestSide > stroke * 2) {
      final inset = bounds.deflate(stroke / 2);
      final innerRadius = (clampedRadius - stroke / 2).clamp(
        0.0,
        inset.shortestSide / 2,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(inset, Radius.circular(innerRadius)),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..color = color.withValues(alpha: pressed ? 0.72 : 0.45),
      );
    }
  }

  @override
  bool shouldRepaint(FocusHighlightPainter old) =>
      old.visible != visible ||
      old.pressed != pressed ||
      old.color != color ||
      old.radius != radius ||
      old.outset != outset;
}
