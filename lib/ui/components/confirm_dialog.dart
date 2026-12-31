import 'package:flutter/material.dart';

import '../shared/theme/theme.dart';
import 'adaptive_sheet.dart';
import 'buttons.dart';
import 'dialog_actions.dart';
import 'remote/remote.dart';

/// Asks before an action that can't be undone; true when confirmed. A
/// bottom sheet on a phone, the floating dialog elsewhere. [extra] goes under
/// the message, e.g. a choice that belongs to the action. A TV remote starts
/// on Cancel when [destructive], else on the action.
Future<bool> confirm(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  String cancelLabel = 'Cancel',
  bool destructive = true,
  Widget? extra,
}) async {
  final result = await showAdaptiveSheet<bool>(
    context,
    maxWidth: 440,
    builder: (context) {
      final c = context.colors;
      // All of it scrolls: in a short window at large text even the title
      // and actions may not fit.
      return FocusScroll(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: context.type.title.copyWith(color: c.foreground),
            ),
            const SizedBox(height: Space.s8),
            Text(
              message,
              style: context.type.body.copyWith(color: c.foregroundSecondary),
            ),
            if (extra != null) ...[const SizedBox(height: Space.s16), extra],
            const SizedBox(height: Space.s24),
            DialogActions(
              children: [
                InitialFocus(
                  enabled: destructive,
                  child: SButton.ghost(
                    label: cancelLabel,
                    onPressed: () => Navigator.pop(context, false),
                  ),
                ),
                InitialFocus(
                  enabled: !destructive,
                  child: destructive
                      ? SButton.destructive(
                          label: confirmLabel,
                          onPressed: () => Navigator.pop(context, true),
                        )
                      : SButton.primary(
                          label: confirmLabel,
                          onPressed: () => Navigator.pop(context, true),
                        ),
                ),
              ],
            ),
          ],
        ),
      );
    },
  );
  return result ?? false;
}
