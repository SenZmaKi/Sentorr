import 'package:flutter/material.dart';

import '../../shared/layout/adaptive.dart';
import '../../shared/theme/theme.dart';
import '../interactive.dart';
import '../remote/remote.dart';

/// A row of the device picker: icon and name, a quieter line when there is
/// something to say, and a mark for its state.
class PlaceRow extends StatelessWidget {
  const PlaceRow({
    super.key,
    required this.icon,
    required this.name,
    required this.onTap,
    this.detail,
    this.mark,
    this.selected,
    this.first = false,
    this.announce = false,
  });

  final IconData icon;
  final String name;
  final String? detail;

  /// Trails the row, e.g. a check. [detail] or [selected] says it aloud.
  final Widget? mark;

  /// Null for a row that is not one of the choices.
  final bool? selected;

  /// Dimmed when null; [detail] then says why.
  final VoidCallback? onTap;

  /// Has focus when the picker opens.
  final bool first;

  /// Read out as it changes, e.g. a failure.
  final bool announce;

  @override
  Widget build(BuildContext context) {
    final c = context.colors, type = context.type;
    final text = MediaQuery.textScalerOf(context);
    final row = Interactive(
      onTap: onTap,
      selected: selected,
      semanticLabel: [name, ?detail].join(', '),
      builder: (context, s) => AnimatedContainer(
        duration: Motion.hover,
        // Room for the second line even without one, so it can come and go
        // without moving the rows beneath.
        constraints: BoxConstraints(
          minHeight:
              text.scale(type.label.fontSize!) * type.label.height! +
              text.scale(type.bodySmall.fontSize!) * type.bodySmall.height! +
              Space.s8 * 2,
        ),
        padding: const EdgeInsets.symmetric(
          horizontal: Space.s12,
          vertical: Space.s8,
        ),
        decoration: BoxDecoration(
          color: s.pressed
              ? c.statePressed
              : s.hovered
              ? c.stateHover
              : selected ?? false
              ? c.selection
              : c.stateHover.clear,
          borderRadius: BorderRadius.circular(Radii.control),
        ),
        child: Row(
          children: [
            Icon(
              icon,
              size: IconSizes.navigation,
              color: s.enabled ? c.foreground : c.foregroundMuted,
            ),
            const SizedBox(width: Space.s12),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    style: type.label.copyWith(
                      color: s.enabled ? c.foreground : c.foregroundMuted,
                    ),
                  ),
                  if (detail != null)
                    Text(
                      detail!,
                      style: type.bodySmall.copyWith(
                        color: s.enabled
                            ? c.foregroundSecondary
                            : c.foregroundMuted,
                      ),
                    ),
                ],
              ),
            ),
            if (mark != null) ...[const SizedBox(width: Space.s12), mark!],
          ],
        ),
      ),
    );
    return _FirstFocus(
      enabled: first,
      child: Semantics(liveRegion: announce, child: row),
    );
  }
}

/// [InitialFocus], and the same for a keyboard, which that leaves alone.
class _FirstFocus extends StatefulWidget {
  const _FirstFocus({required this.enabled, required this.child});

  final bool enabled;
  final Widget child;

  @override
  State<_FirstFocus> createState() => _FirstFocusState();
}

class _FirstFocusState extends State<_FirstFocus> {
  final _node = FocusNode(canRequestFocus: false, skipTraversal: true);

  @override
  void initState() {
    super.initState();
    if (!widget.enabled) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || context.input == InputMode.remote) return;
      _node.traversalDescendants.firstOrNull?.requestFocus();
    });
  }

  @override
  void dispose() {
    _node.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => InitialFocus(
    enabled: widget.enabled,
    child: Focus(
      focusNode: _node,
      includeSemantics: false,
      child: widget.child,
    ),
  );
}
