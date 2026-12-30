import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../following/auto_download_skips.dart';
import '../../library/models.dart';
import '../../library/notifier.dart';
import '../../shared/errors/error_reports.dart';
import '../../smart_downloads/dismissals.dart';
import '../../sync/copies.dart';
import '../components/confirm_dialog.dart';
import 'download_actions.dart';

/// Cancels the copies and unfinished downloads [wanted] picks. One that
/// finishes meanwhile stays.
Future<void> cancelGroup(
  ProviderContainer container,
  bool Function(LibraryEntry) wanted,
) async {
  final copies = container.read(peerCopiesProvider);
  for (final c in container.read(copyingProvider).values) {
    if (!wanted(c.entry)) continue;
    await leaveOut(container, c.entry);
    await copies.cancel(c.entry.id);
  }
  final library = container.read(libraryProvider.notifier);
  final unfinished = [
    for (final e in container.read(libraryProvider))
      if (wanted(e) && library.stateOf(e) is! Downloaded) e,
  ];
  await Future.wait([for (final e in unfinished) leaveOut(container, e)]);
  await library.removeEntries(unfinished, unfinished: true);
}

/// Asks before deleting the finished [entry]; [meanwhile] says it finished
/// while something else was asked.
Future<void> deleteFinished(
  ProviderContainer container,
  BuildContext context,
  LibraryEntry entry, {
  bool meanwhile = false,
}) async {
  final label = itemLabel(entry.item);
  if (!await confirm(
    context,
    title: meanwhile ? 'It finished. Delete it anyway?' : 'Delete download?',
    message:
        '${meanwhile ? '$label finished downloading meanwhile. It' : label} '
        'will be removed from this device. You can still stream it.'
        '${entry.origin == LibraryOrigin.series ? ' It will not download on its own again.' : ''}',
    confirmLabel: 'Delete',
    cancelLabel: meanwhile ? 'Keep it' : 'Cancel',
  )) {
    return;
  }
  // Only the file asked about: one that replaced it stays.
  final library = container.read(libraryProvider.notifier);
  if (!entry.sameFile(library.entry(entry.id))) return;
  await leaveOut(container, entry);
  await library.removeEntries([entry]);
}

/// Keeps [entry] from downloading on its own again, as the viewer removed
/// it. Their own downloads never do.
Future<void> leaveOut(ProviderContainer container, LibraryEntry entry) =>
    switch (entry.origin) {
      LibraryOrigin.manual => Future.value(),
      LibraryOrigin.series =>
        container.read(autoDownloadSkipsProvider).add(entry.id),
      LibraryOrigin.smart =>
        container.read(smartDismissalsProvider).add(entry.id),
    };

/// Runs [action], showing its failure under [title].
Future<void> reported(String title, Future<void> Function() action) async {
  try {
    await action();
  } catch (error, stack) {
    ErrorReports.report(title, error, stack);
  }
}
