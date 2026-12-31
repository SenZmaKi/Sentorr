import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../downloads/manager.dart';
import '../../../downloads/models.dart';
import '../../../library/models.dart';
import '../../../player/torrent_search.dart';
import '../../../torrents/providers.dart';
import '../../../torrents/resolution_models.dart';
import '../../components/adaptive_sheet.dart';
import '../../components/buttons.dart';
import '../../components/dialog_actions.dart';
import '../../components/remote/remote.dart';
import '../../shared/download_actions.dart';
import '../../shared/theme/theme.dart';
import '../../shared/title_format.dart';
import '../launch/launch_states.dart';
import '../torrent_picker/torrent_search_view.dart';

/// Lets the viewer pick another torrent for [entry]'s download; null when
/// they keep the one it has.
Future<TorrentCandidate?> askForTorrent(
  BuildContext context,
  LibraryEntry entry,
) => showAdaptiveSheet<TorrentCandidate>(
  context,
  maxWidth: 720,
  builder: (_) => ChangeTorrentDialog(entry: entry),
);

/// The torrents found for [entry], with the one it is on marked, and what
/// moving to another does to what has arrived.
class ChangeTorrentDialog extends ConsumerStatefulWidget {
  const ChangeTorrentDialog({super.key, required this.entry});

  final LibraryEntry entry;

  @override
  ConsumerState<ChangeTorrentDialog> createState() =>
      _ChangeTorrentDialogState();
}

class _ChangeTorrentDialogState extends ConsumerState<ChangeTorrentDialog> {
  late final _search = TorrentSearchController(
    widget.entry.item,
    ref.read(torrentSearchProvider),
  );
  final _use = GlobalKey<FocusSpotState>();

  @override
  void initState() {
    super.initState();
    unawaited(_search.search(null));
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final type = context.type;
    final current = widget.entry.infoHash.toLowerCase();
    final filters = ref.watch(torrentFiltersProvider);
    final (bytes, failed) = ref.watch(
      downloadsProvider.select((all) {
        final d = all.value
            ?.where((d) => d.id == widget.entry.downloadId)
            .firstOrNull;
        return (d?.downloadedBytes ?? 0, d?.status == DownloadStatus.failed);
      }),
    );
    return ListenableBuilder(
      listenable: _search,
      builder: (context, _) {
        final picked = _search.visible(filters, _search.found);
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              itemLabel(widget.entry.item),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: type.bodySmall.copyWith(color: c.foregroundMuted),
            ),
            const SizedBox(height: Space.s4),
            Text(
              'Change torrent',
              style: type.title.copyWith(color: c.foreground),
            ),
            const SizedBox(height: Space.s12),
            if (bytes > 0)
              LaunchNote([
                'The new torrent starts from the beginning. The '
                    '${sizeLabel(bytes)} already downloaded is deleted once '
                    'it starts sending data.',
                if (failed) 'Try again goes on from it instead.',
              ])
            else
              Text(
                'The download moves over once the new torrent starts '
                'sending data.',
                style: type.bodySmall.copyWith(color: c.foregroundSecondary),
              ),
            const SizedBox(height: Space.s16),
            Flexible(
              child: TorrentSearchView(
                search: _search,
                options: _search.found,
                current: current,
                onChosen: () => _use.currentState?.focus(),
              ),
            ),
            const SizedBox(height: Space.s24),
            DialogActions(
              children: [
                InitialFocus(
                  enabled: _search.searching,
                  child: SButton.ghost(
                    label: 'Cancel',
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ),
                FocusSpot(
                  key: _use,
                  child: SButton.primary(
                    label: 'Use this torrent',
                    icon: Icons.swap_horiz_rounded,
                    onPressed: picked == null
                        ? null
                        : () => Navigator.of(context).pop(picked),
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}
