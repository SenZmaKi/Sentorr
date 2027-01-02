import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../downloads/manager.dart';
import '../../../downloads/models.dart';
import '../../../downloads/rules.dart';
import '../../../library/models.dart';
import '../../../library/notifier.dart';
import '../../../library/torrent_changes.dart';
import '../../../settings/notifier.dart';
import '../../../shared/errors/error_reports.dart';
import '../../../smart_downloads/controller.dart';
import '../../../sync/elsewhere.dart';
import '../../components/buttons.dart';
import '../../components/confirm_dialog.dart';
import '../../components/download_menu.dart';
import '../../components/menu.dart';
import '../../components/progress_track.dart';
import '../../shared/download_actions.dart';
import '../../shared/layout/adaptive.dart';
import '../../shared/theme/theme.dart';
import '../../shared/verify_download.dart';
import 'row_frame.dart';
import 'transfer_facts.dart';
import 'transfer_stats.dart';
import '../../components/device_icon.dart';

/// Torrents more than one download is fetching from.
final _sharedTorrentsProvider = Provider<Set<String>>(
  (ref) => sharedTorrents(ref.watch(downloadsProvider).value ?? const []),
);

/// One downloaded or downloading item: its artwork, names, where the
/// transfer stands, and what can be done with it. A row on the page plane.
class DownloadRow extends ConsumerWidget {
  const DownloadRow({
    super.key,
    required this.entry,
    required this.state,
    this.download,
    this.compact = false,
  });

  final LibraryEntry entry;
  final OfflineState state;
  final DownloadItem? download;
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final removal = ref.watch(
      pendingRemovalsProvider.select((all) => all[entry.id]),
    );
    final leaving = removal != null && removal.entry.sameFile(entry);
    final change = ref.watch(
      torrentChangesProvider.select((all) => all[entry.id]),
    );
    final hash = download?.infoHash;
    final facts = transferFacts(
      entry,
      state,
      download,
      shared:
          hash != null &&
          ref.watch(_sharedTorrentsProvider.select((s) => s.contains(hash))),
      settings: ref.watch(settingsProvider.select((s) => s.downloads)).queue,
    );
    return DownloadRowFrame(
      item: entry.item,
      selectionId: entry.id,
      status: leaving
          ? (
              Icons.delete_outline_rounded,
              removal.waitsFor == null
                  ? 'Deleting…'
                  : 'Deleted once done: ${removal.waitsFor}',
              RowTone.neutral,
            )
          : change != null
          ? (
              Icons.swap_horiz_rounded,
              change.cancel == null
                  ? 'Changing torrent'
                  : 'Trying another torrent',
              RowTone.info,
            )
          : rowStatus(state, download),
      facts: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TransferStats(facts),
          if (state case Downloading(:final progress)) ...[
            const SizedBox(height: Space.s8),
            ProgressTrack.value(progress),
          ],
        ],
      ),
      note: change == null ? _note : 'To ${change.torrent.name}',
      onTap: () => ref.playDownload(entry),
      actions: leaving
          ? [
              if (removal.waitsFor != null)
                SIconButton(
                  icon: Icons.undo_rounded,
                  tooltip: "Don't delete",
                  onPressed: () => ref.undoDelete(entry),
                ),
            ]
          : change != null
          ? [
              if (change.cancel case final cancel?)
                SIconButton(
                  icon: Icons.undo_rounded,
                  tooltip: 'Keep current torrent',
                  onPressed: cancel,
                ),
            ]
          : entry.origin == LibraryOrigin.smart
          ? _smartActions(context, ref)
          : _actions(context, ref),
      compact: compact,
    );
  }

  String? get _note => switch (state) {
    DownloadFailed(:final error) => error,
    _ when entry.origin == LibraryOrigin.series =>
      'Downloaded on its own · may go once watched',
    _ => entry.reason,
  };

  /// Smart downloads come and go on their own: the viewer keeps one or
  /// lets another be picked instead.
  List<Widget> _smartActions(BuildContext context, WidgetRef ref) => [
    _keep(ref),
    SIconButton(
      icon: Icons.close_rounded,
      tooltip: 'Remove and pick something else',
      onPressed: () async {
        final smart = ref.read(smartDownloadsProvider);
        final ok = await confirm(
          context,
          title: 'Remove this download?',
          message: 'Its file is deleted and something else is picked instead.',
          confirmLabel: 'Remove',
        );
        if (!ok) return;
        try {
          await smart.remove(entry.id);
        } catch (error, stack) {
          ErrorReports.report(
            "Couldn't remove ${itemLabel(entry.item)}",
            error,
            stack,
          );
        }
      },
    ),
  ];

  Widget _keep(WidgetRef ref) => SIconButton(
    icon: Icons.bookmark_add_outlined,
    tooltip: 'Keep download',
    onPressed: () => ref.keepDownload(entry),
  );

  /// On a phone a transfer's lesser actions fold into a menu, so its name
  /// and status keep their room.
  bool get _folds => switch (state) {
    Downloading(:final status) => compact && status != OfflineProgress.copying,
    _ => false,
  };

  Widget _changeTorrent(BuildContext context, WidgetRef ref) => SIconButton(
    icon: Icons.swap_horiz_rounded,
    tooltip: 'Change torrent',
    onPressed: () => ref.changeTorrent(context, entry),
  );

  List<Widget> _actions(BuildContext context, WidgetRef ref) => [
    if (entry.automatic && state is! DownloadFailed && !_folds) _keep(ref),
    ...switch (state) {
      Downloading(status: OfflineProgress.copying) => [
        SIconButton(
          icon: Icons.close_rounded,
          tooltip: 'Cancel copy',
          onPressed: () => ref.cancelDownload(context, entry),
        ),
      ],
      Downloading(:final status) => [
        if (status == OfflineProgress.paused)
          SIconButton(
            key: const ValueKey('pause'),
            icon: Icons.play_arrow_rounded,
            tooltip: 'Resume download',
            onPressed: () => ref.resumeDownload(entry),
          )
        else
          SIconButton(
            key: const ValueKey('pause'),
            icon: Icons.pause_rounded,
            tooltip: 'Pause download',
            onPressed: () => ref.pauseDownload(entry),
          ),
        if (_folds)
          ActionMenu(
            title: itemLabel(entry.item),
            actions: downloadMenu(context, ref, state),
            builder: (context, menu) => SIconButton(
              icon: Icons.more_vert_rounded,
              tooltip: 'More actions',
              onPressed: () => menu.isOpen ? menu.close() : menu.open(),
            ),
          )
        else ...[
          _changeTorrent(context, ref),
          SIconButton(
            icon: Icons.close_rounded,
            tooltip: 'Cancel download',
            onPressed: () => ref.cancelDownload(context, entry),
          ),
        ],
      ],
      Downloaded() => [
        if (download case final d? when sharing(d))
          SIconButton(
            icon: Icons.cloud_off_outlined,
            tooltip: 'Stop sharing',
            onPressed: () => ref.stopSharing(entry),
          ),
        SIconButton(
          icon: Icons.fact_check_outlined,
          tooltip: 'Verify download',
          onPressed: () => verifyDownload(context, entry),
        ),
        // A TV has nothing to show folders with.
        if (context.input != InputMode.remote)
          SIconButton(
            icon: Icons.folder_open_rounded,
            tooltip: 'Show in folder',
            onPressed: () => ref.showDownload(entry),
          ),
        SIconButton(
          icon: Icons.delete_outline_rounded,
          tooltip: 'Delete download',
          onPressed: () => ref.deleteDownload(context, entry),
        ),
      ],
      DownloadFailed(:final resumable) => [
        if (ref.watch(elsewhereOfProvider(entry.id)) case final held?
            when held.finished)
          SIconButton(
            icon: deviceIcon(held.kind),
            tooltip: 'Copy here from ${held.device}',
            onPressed: () => ref.copyHere(held),
          ),
        SIconButton(
          icon: Icons.refresh_rounded,
          tooltip: 'Try again',
          onPressed: () => ref.retryDownload(context, entry),
        ),
        if (resumable) _changeTorrent(context, ref),
        SIconButton(
          icon: Icons.close_rounded,
          tooltip: 'Remove',
          onPressed: () => ref.deleteDownload(context, entry),
        ),
      ],
      _ => const <Widget>[],
    },
  ];
}
