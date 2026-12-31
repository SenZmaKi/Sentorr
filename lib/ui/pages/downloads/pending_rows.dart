import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../library/notifier.dart';
import '../../../library/pending_downloads.dart';
import '../../../player/models.dart';
import '../../../sync/copies.dart';
import '../../components/buttons.dart';
import '../../components/cards/card_parts.dart';
import '../../components/remote/remote.dart';
import '../../shared/download_actions.dart';
import '../../shared/play_route.dart';
import '../../shared/title_format.dart';
import 'download_destination.dart';
import 'row_frame.dart';
import 'transfer_stats.dart';

/// Downloads asked for but not queued yet, then copies that failed: each
/// named, with a way out.
class PendingRows extends ConsumerWidget {
  const PendingRows({super.key, required this.first, required this.compact});

  /// The first row's place among all a remote steps through.
  final int first;
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rows = [
      for (final p in ref.watch(pendingDownloadsProvider).values)
        _at(
          p.item,
          id: p.item.id,
          key: ValueKey('pending-${p.item.id}'),
          DownloadRowFrame(
            item: p.item,
            status: switch (p.stage) {
              PendingStage.finding => (
                Icons.manage_search_rounded,
                'Finding a torrent',
                RowTone.neutral,
              ),
              PendingStage.preparing => (
                Icons.hourglass_empty_rounded,
                'Preparing',
                RowTone.neutral,
              ),
            },
            facts: const SizedBox.shrink(),
            onTap: () => ref.playItem(p.item),
            actions: [
              SIconButton(
                icon: Icons.close_rounded,
                tooltip: 'Cancel download',
                onPressed: p.cancel,
              ),
            ],
            compact: compact,
          ),
        ),
      for (final f in ref.watch(failedCopiesProvider).values)
        _at(
          f.entry.item,
          id: 'failed-copy-${f.entry.id}',
          key: ValueKey('failed-copy-${f.entry.id}'),
          DownloadRowFrame(
            item: f.entry.item,
            status: (
              Icons.error_outline_rounded,
              'Copy from ${f.from} failed',
              RowTone.error,
            ),
            facts: TransferStats([
              if (f.partialBytes > 0)
                MetaItem(
                  '${sizeLabel(f.partialBytes)} of '
                  '${sizeLabel(f.entry.bytes ?? f.partialBytes)}',
                  technical: true,
                ),
            ]),
            note: f.error,
            onTap: () => ref.playItem(f.entry.item),
            actions: [
              SIconButton(
                icon: Icons.refresh_rounded,
                tooltip: 'Try copying again',
                onPressed: () => ref.read(peerCopiesProvider).retry(f.entry.id),
              ),
              SIconButton(
                icon: Icons.close_rounded,
                tooltip: 'Discard copy',
                onPressed: () => ref.discardCopy(context, f),
              ),
            ],
            compact: compact,
          ),
        ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, row) in rows.indexed) ...[
          if (i > 0) const Divider(),
          FocusItem(
            key: row.key,
            index: first + i,
            // An item's id, which its row goes by once queued.
            id: row.id,
            child: row.child,
          ),
        ],
      ],
    );
  }

  /// [row], where links to [item] land.
  static ({Key key, Object id, Widget child}) _at(
    PlaybackItem item,
    Widget row, {
    required Object id,
    required Key key,
  }) => (
    key: key,
    id: id,
    child: DownloadDestination(isAt: (place) => place.covers(item), child: row),
  );
}
