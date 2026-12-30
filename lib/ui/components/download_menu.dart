import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../library/models.dart';
import '../../library/notifier.dart';
import '../../library/pending_downloads.dart';
import '../../library/torrent_changes.dart';
import '../shared/download_actions.dart';
import '../shared/verify_download.dart';
import 'menu.dart';

/// What a started download's button offers in [state]: [pending] while it
/// is not queued yet, [removal] while its file is on its way out, [change]
/// while it moves to another torrent.
List<MenuAction> downloadMenu(
  BuildContext context,
  WidgetRef ref,
  OfflineState state, {
  PendingRemoval? removal,
  PendingDownload? pending,
  TorrentChange? change,
}) => switch (state) {
  Downloading() || DownloadFailed() when change != null => [
    if (change.cancel case final cancel?)
      MenuAction(
        'Keep current torrent',
        icon: Icons.undo_rounded,
        onPressed: cancel,
      ),
  ],
  Planning() => [
    if (pending != null)
      MenuAction(
        'Cancel download',
        icon: Icons.close_rounded,
        destructive: true,
        onPressed: pending.cancel,
      ),
  ],
  Downloading(:final entry, status: OfflineProgress.copying) => [
    ..._keep(ref, entry),
    MenuAction(
      'Cancel copy',
      icon: Icons.close_rounded,
      destructive: true,
      onPressed: () => ref.cancelDownload(context, entry),
    ),
  ],
  Downloading(:final entry, :final status) => [
    if (status == OfflineProgress.paused)
      MenuAction(
        'Resume download',
        icon: Icons.play_arrow_rounded,
        onPressed: () => ref.resumeDownload(entry),
      )
    else
      MenuAction(
        'Pause download',
        icon: Icons.pause_rounded,
        onPressed: () => ref.pauseDownload(entry),
      ),
    if (entry.origin != LibraryOrigin.smart)
      MenuAction(
        'Change torrent',
        icon: Icons.swap_horiz_rounded,
        onPressed: () => ref.changeTorrent(context, entry),
      ),
    ..._keep(ref, entry),
    MenuAction(
      'Cancel download',
      icon: Icons.close_rounded,
      destructive: true,
      onPressed: () => ref.cancelDownload(context, entry),
    ),
  ],
  Downloaded(:final entry) => [
    MenuAction(
      'Play',
      icon: Icons.play_arrow_rounded,
      onPressed: () => ref.playDownload(entry),
    ),
    MenuAction(
      'Verify download',
      icon: Icons.fact_check_outlined,
      onPressed: () => verifyDownload(context, entry),
    ),
    MenuAction(
      'Show in folder',
      icon: Icons.folder_open_rounded,
      onPressed: () => ref.showDownload(entry),
    ),
    ..._keep(ref, entry),
    if (removal != null &&
        removal.waitsFor != null &&
        removal.entry.sameFile(entry))
      MenuAction(
        "Don't delete",
        icon: Icons.undo_rounded,
        onPressed: () => ref.undoDelete(entry),
      )
    else
      MenuAction(
        'Delete download',
        icon: Icons.delete_outline_rounded,
        destructive: true,
        onPressed: () => ref.deleteDownload(context, entry),
      ),
  ],
  DownloadFailed(:final entry, :final resumable) => [
    MenuAction(
      'Try again',
      icon: Icons.refresh_rounded,
      onPressed: () => ref.retryDownload(context, entry),
    ),
    if (resumable && entry.origin != LibraryOrigin.smart)
      MenuAction(
        'Change torrent',
        icon: Icons.swap_horiz_rounded,
        onPressed: () => ref.changeTorrent(context, entry),
      ),
    MenuAction(
      'Remove',
      icon: Icons.close_rounded,
      destructive: true,
      onPressed: () => ref.deleteDownload(context, entry),
    ),
  ],
  NotDownloaded() => const [],
};

/// Automatic downloads can be made the viewer's own.
List<MenuAction> _keep(WidgetRef ref, LibraryEntry entry) => [
  if (entry.automatic)
    MenuAction(
      'Keep download',
      icon: Icons.bookmark_add_outlined,
      onPressed: () => ref.keepDownload(entry),
    ),
];
