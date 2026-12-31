import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../following/notifier.dart';
import '../../../watching/notifier.dart';
import '../../components/adaptive_sheet.dart';
import '../../components/buttons.dart';
import '../../components/dialog_actions.dart';
import '../../shared/theme/theme.dart';

enum _Removal { hide, forget }

/// Takes the movies and series [ids] off Continue watching once confirmed:
/// either only off the shelf, or with their progress forgotten too.
Future<void> removeFromContinue(
  BuildContext context,
  WidgetRef ref,
  List<String> ids, {
  required String title,
}) async {
  final history = ref.read(watchHistoryProvider.notifier);
  final following = ref.read(followedSeriesProvider.notifier);
  final choice = await _ask(context, title, one: ids.length == 1);
  if (choice == null) return;
  // Also what has no progress to forget, such as a collection's next movie.
  await history.hide(ids);
  if (choice == _Removal.hide) return;
  for (final id in ids) {
    // The history first: progress is recovered from it otherwise.
    await history.remove(id);
    await following.forgetProgress(id);
  }
}

Future<_Removal?> _ask(
  BuildContext context,
  String title, {
  required bool one,
}) => showAdaptiveSheet<_Removal>(
  context,
  maxWidth: 480,
  builder: (context) {
    final c = context.colors;
    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: context.type.title.copyWith(color: c.foreground)),
          const SizedBox(height: Space.s8),
          Text(
            one
                ? 'Your progress is kept, and it comes back when you play it '
                      'again. Forget progress instead to mark it unwatched '
                      'and play it from the start.'
                : 'Your progress is kept, and each title comes back when you '
                      'play it again. Forget progress instead to mark them '
                      'all unwatched and play them from the start.',
            style: context.type.body.copyWith(color: c.foregroundSecondary),
          ),
          const SizedBox(height: Space.s24),
          DialogActions(
            children: [
              SButton.ghost(
                label: 'Cancel',
                onPressed: () => Navigator.pop(context),
              ),
              SButton.destructive(
                label: 'Forget progress',
                onPressed: () => Navigator.pop(context, _Removal.forget),
              ),
              SButton.primary(
                label: one ? 'Remove' : 'Clear',
                onPressed: () => Navigator.pop(context, _Removal.hide),
              ),
            ],
          ),
        ],
      ),
    );
  },
);
