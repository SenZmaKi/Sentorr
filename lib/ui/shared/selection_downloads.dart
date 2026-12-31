import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../downloads/manager.dart';
import '../../downloads/models.dart';
import '../../library/models.dart';
import '../../library/notifier.dart';
import '../../smart_downloads/controller.dart';
import '../components/confirm_dialog.dart';
import '../components/selection/selection.dart';
import '../pages/downloads/transfer_facts.dart';
import 'download_removal.dart';
import 'title_format.dart';

/// Everything that can be done to the downloads among [ids], each offered
/// only while it applies to one of them.
List<SelectionAction> downloadSelectionActions(WidgetRef ref, Set<String> ids) {
  final picked = _watch(ref, ids);
  List<LibraryEntry> having(bool Function(OfflineState) test) => [
    for (final (entry, state) in picked)
      if (test(state)) entry,
  ];
  final running = having((s) => _transferring(s) && !_paused(s)),
      paused = having(_paused);
  final automatic = [
    for (final (entry, state) in picked)
      if (entry.automatic && state is! DownloadFailed) entry,
  ];
  return [
    if (paused.isNotEmpty)
      SelectionAction(
        _count('Resume', paused, ids),
        icon: Icons.play_arrow_rounded,
        run: (context) async => _start(
          "Couldn't resume ${_downloads(paused.length)}",
          _resume(_container(context), paused),
        ),
      ),
    if (running.isNotEmpty)
      SelectionAction(
        _count('Pause', running, ids),
        icon: Icons.pause_rounded,
        run: (context) async => _start(
          "Couldn't pause ${_downloads(running.length)}",
          _pause(_container(context), running),
        ),
      ),
    if (automatic.isNotEmpty)
      SelectionAction(
        _count('Keep', automatic, ids),
        icon: Icons.bookmark_add_outlined,
        run: (context) async {
          final smart = _container(context).read(smartDownloadsProvider);
          return _start(
            "Couldn't keep ${_downloads(automatic.length)}",
            _each(automatic, (e) => smart.keep(e.id)),
          );
        },
      ),
    ...removalSelectionActions(ref, ids),
  ];
}

/// Cancelling and deleting the downloads among [ids].
List<SelectionAction> removalSelectionActions(WidgetRef ref, Set<String> ids) {
  final picked = _watch(ref, ids);
  final unfinished = [
    for (final (entry, state) in picked)
      if (state is Downloading) entry,
  ];
  final settled = [
    for (final (entry, state) in picked)
      if (state is Downloaded || state is DownloadFailed) entry,
  ];
  return [
    if (unfinished.isNotEmpty)
      SelectionAction(
        _named('Cancel', unfinished, ids),
        icon: Icons.cancel_outlined,
        destructive: true,
        run: (context) => _cancel(context, unfinished),
      ),
    if (settled.isNotEmpty)
      SelectionAction(
        _named('Delete', settled, ids),
        icon: Icons.delete_outline_rounded,
        destructive: true,
        run: (context) => _delete(context, settled),
      ),
  ];
}

/// Those of [ids] with a download, and where each stands.
List<(LibraryEntry, OfflineState)> _watch(WidgetRef ref, Set<String> ids) {
  final copying = ref.watch(copyingProvider);
  final entries = {for (final e in ref.watch(libraryProvider)) e.id: e};
  final leaving = ref.watch(pendingRemovalsProvider);
  return [
    for (final id in ids)
      if (!leaving.containsKey(id))
        if (copying[id]?.entry ?? entries[id] case final entry?)
          (entry, ref.watch(offlineStateProvider(id))),
  ];
}

bool _paused(OfflineState s) =>
    s is Downloading && s.status == OfflineProgress.paused;

/// From a torrent; a copy from another device can only be cancelled.
bool _transferring(OfflineState s) =>
    s is Downloading && s.status != OfflineProgress.copying;

/// [verb], saying how many when it is not for everything selected.
String _count(String verb, List<LibraryEntry> of, Set<String> ids) =>
    of.length == ids.length ? verb : '$verb ${of.length}';

/// [_count] for a surface that is not all downloads, naming them.
String _named(String verb, List<LibraryEntry> of, Set<String> ids) =>
    of.length == ids.length
    ? '$verb download${of.length == 1 ? '' : 's'}'
    : '$verb ${_downloads(of.length)}';

String _downloads(int n) => n == 1 ? '1 download' : '$n downloads';

ProviderContainer _container(BuildContext context) =>
    ProviderScope.containerOf(context, listen: false);

/// Lets [work] go on, its failure shown once under [title]. True, for a
/// selection done with.
bool _start(String title, Future<void> work) {
  unawaited(reported(title, () => work));
  return true;
}

/// Runs [action] for each of [entries]; one failing does not stop the rest.
/// Throws the first failure once all were tried.
Future<void> _each(
  Iterable<LibraryEntry> entries,
  Future<void> Function(LibraryEntry entry) action,
) async {
  (Object, StackTrace)? failure;
  for (final entry in entries) {
    try {
      await action(entry);
    } catch (error, stack) {
      failure ??= (error, stack);
    }
  }
  if (failure case (final error, final stack)) {
    Error.throwWithStackTrace(error, stack);
  }
}

/// Those waiting for a slot first, so none takes one the others give up.
Future<void> _pause(ProviderContainer container, List<LibraryEntry> entries) {
  final queue = container.read(downloadQueueProvider);
  final status = {for (final d in queue.items) d.id: d.status};
  bool moving(LibraryEntry e) =>
      status[e.downloadId] == DownloadStatus.downloading;
  return _each(
    [
      ...entries.where((e) => !moving(e)),
      ...entries.where(moving),
    ].where((e) => status.containsKey(e.downloadId)),
    (e) => queue.pause(e.downloadId),
  );
}

Future<void> _resume(ProviderContainer container, List<LibraryEntry> entries) {
  final library = container.read(libraryProvider.notifier);
  return _each(entries, (e) => library.retry(e.id));
}

Future<bool> _cancel(BuildContext context, List<LibraryEntry> entries) async {
  final container = _container(context);
  final n = entries.length;
  final arrived = entries.fold(0, (sum, e) {
    final state = container.read(offlineStateProvider(e.id));
    return sum +
        (state is Downloading
            ? (_sizeOf(container, e, state) * state.progress).round()
            : 0);
  });
  if (!await confirm(
    context,
    title: 'Cancel ${_downloads(n)}?',
    message: [
      arrived > 0
          ? 'The ${sizeLabel(arrived)} already here is deleted.'
          : 'Anything already here is deleted.',
      'Any that finish first are kept.',
      ?_automatic(entries),
    ].join(' '),
    confirmLabel: 'Cancel ${_downloads(n)}',
    cancelLabel: 'Keep downloading',
  )) {
    return false;
  }
  final asked = {for (final e in entries) e.id: e};
  return _start(
    "Couldn't cancel ${_downloads(n)}",
    // Only what was asked about: one replaced or finished since stays.
    cancelGroup(container, (e) => asked[e.id]?.sameFile(e) ?? false),
  );
}

Future<bool> _delete(BuildContext context, List<LibraryEntry> entries) async {
  final container = _container(context);
  final library = container.read(libraryProvider.notifier);
  final n = entries.length;
  final size = entries.fold(0, (sum, e) {
    final state = library.stateOf(e);
    return sum +
        (state is DownloadFailed
            ? state.partialBytes
            : _sizeOf(container, e, state));
  });
  if (!await confirm(
    context,
    title: 'Delete ${_downloads(n)}?',
    message: [
      '${size > 0 ? '${sizeLabel(size)} will be' : 'They will be'} removed '
          'from this device. You can still stream what you delete.',
      ?_automatic(entries),
      if (entries.any((e) => e.origin == LibraryOrigin.smart))
        'Smart downloads pick something else instead.',
    ].join(' '),
    confirmLabel: 'Delete ${_downloads(n)}',
  )) {
    return false;
  }
  final now = [
    for (final e in entries)
      if (e.sameFile(library.entry(e.id)) && library.stateOf(e) is! Downloading)
        library.entry(e.id)!,
  ];
  final smart = container.read(smartDownloadsProvider);
  return _start(
    "Couldn't delete ${_downloads(n)}",
    _each(
      now,
      (e) => e.origin == LibraryOrigin.smart
          ? smart.remove(e.id)
          : deleteEntries(container, [e]),
    ),
  );
}

int _sizeOf(ProviderContainer container, LibraryEntry e, OfflineState state) =>
    sizeOf(
      e,
      container
          .read(downloadQueueProvider)
          .items
          .where((d) => d.id == e.downloadId)
          .firstOrNull,
      state,
    );

String? _automatic(List<LibraryEntry> entries) =>
    entries.any((e) => e.origin == LibraryOrigin.series)
    ? 'Episodes that downloaded on their own will not again.'
    : null;
