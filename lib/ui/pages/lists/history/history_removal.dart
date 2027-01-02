import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../watching/history_log.dart';
import '../../../../watching/models.dart';
import '../../../../watching/notifier.dart';
import '../../../components/confirm_dialog.dart';
import '../../../shared/title_format.dart';

const _kept =
    'Your lists and the episodes marked watched stay as they are. '
    "This can't be undone.";

/// Takes [entries] out of the history once confirmed; false when the viewer
/// thought better of it.
Future<bool> removeFromHistory(
  BuildContext context,
  List<WatchEntry> entries,
) async {
  if (entries.isEmpty) return false;
  final container = ProviderScope.containerOf(context, listen: false);
  final partway = entries.where((e) => !e.seen).length;
  final ok = await confirm(
    context,
    title: 'Remove ${_name(entries)} from your history?',
    message: [
      if (partway > 0)
        entries.length == 1
            ? 'It was left partway and will play from the start.'
            : 'What was left partway will play from the start.',
      _kept,
    ].join(' '),
    confirmLabel: 'Remove',
  );
  if (!ok) return false;
  await container.read(watchHistoryProvider.notifier).removeViewings([
    for (final e in entries) e.viewingKey,
  ]);
  return true;
}

String _name(List<WatchEntry> entries) {
  final first = entries.first;
  if (entries.length == 1) {
    return first.isEpisode
        ? '${first.show.title} ${episodeCode(first.season, first.episode)}'
        : first.show.title;
  }
  return entries.every((e) => e.key == first.key)
      ? '${entries.length} episodes of ${first.show.title}'
      : '${entries.length} entries';
}

/// Empties the history once confirmed.
Future<void> clearHistory(BuildContext context) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final ok = await confirm(
    context,
    title: 'Clear your whole history?',
    message: 'What was left partway will play from the start. $_kept',
    confirmLabel: 'Clear all',
  );
  if (ok) await container.read(watchHistoryProvider.notifier).clear();
}
