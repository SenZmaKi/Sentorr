import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../player/models.dart';
import '../../../player/stream/torrent_playback.dart';
import '../../../player/torrent_search.dart';
import '../../../torrents/providers.dart';
import '../../../torrents/resolution_models.dart';
import '../../components/buttons.dart';
import '../../components/dialog_actions.dart';
import '../../components/remote/focus_targets.dart';
import '../../components/remote/remote.dart';
import '../../components/section_header.dart';
import '../../shared/layout/adaptive.dart';
import '../../shared/theme/theme.dart';
import '../torrent_picker/torrent_search_view.dart';
import 'menu_rows.dart';
import 'player_layout.dart';

/// The torrents found for what is playing, beside the picture, to switch
/// to another. Marks the one streaming and any that failed. Searching under
/// another title replaces the list until the panel closes.
class TorrentsPanel extends ConsumerStatefulWidget {
  const TorrentsPanel({
    super.key,
    required this.item,
    required this.status,
    required this.onSwitch,
    required this.onClose,
  });

  final PlaybackItem item;
  final ValueListenable<StreamStatus?> status;
  final void Function(TorrentCandidate torrent, TorrentResolution? options)
  onSwitch;
  final VoidCallback onClose;

  @override
  ConsumerState<TorrentsPanel> createState() => _TorrentsPanelState();
}

class _TorrentsPanelState extends ConsumerState<TorrentsPanel> {
  late final _search = TorrentSearchController(
    widget.item,
    ref.read(torrentSearchProvider),
  );

  /// Around the button that streams the one picked.
  final _stream = FocusNode(
    debugLabel: 'Stream torrent',
    canRequestFocus: false,
    skipTraversal: true,
  );
  TorrentCandidate? _pick;

  /// With a remote, picking a torrent leads straight to streaming it, rather
  /// than past every other one listed. Back up returns to the list.
  void _picked() {
    final picked = _search.selected;
    if (picked == _pick) return;
    _pick = picked;
    if (picked == null || context.input != InputMode.remote) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _stream.traversalDescendants
          .where(isFocusTarget)
          .firstOrNull
          ?.requestFocus();
    });
  }

  @override
  void initState() {
    super.initState();
    _search.addListener(_picked);
    // An item opened from a remembered torrent has no list to offer yet.
    if (widget.status.value?.options == null) unawaited(_search.search(null));
  }

  @override
  void dispose() {
    _search.dispose();
    _stream.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dense = context.playerLayout.handheld;
    final gap = dense ? Space.s8 : Space.s16;
    final filters = ref.watch(torrentFiltersProvider);
    // Sized by the player's panel slot.
    return PlayerMenuSurface(
      padding: EdgeInsets.all(dense ? Space.s12 : Space.s16),
      child: ListenableBuilder(
        listenable: Listenable.merge([widget.status, _search]),
        builder: (context, _) {
          final status = widget.status.value;
          final options = _search.found ?? status?.options;
          final playing = status?.stage == StreamStage.streaming
              ? status?.torrent
              : null;
          final selected = _search.visible(filters, options);
          final count = options?.candidates.length;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SectionHeader(
                icon: Icons.swap_horiz_rounded,
                title: 'Torrents',
                subtitle: playing == null
                    ? 'Choose what to stream from'
                    : 'Switch without losing your place',
                count: count == null ? null : '$count found',
                action: SIconButton(
                  icon: Icons.close_rounded,
                  tooltip: 'Close (t)',
                  onPressed: widget.onClose,
                ),
              ),
              SizedBox(height: gap),
              Expanded(
                child: InitialFocus(
                  child: TorrentSearchView(
                    search: _search,
                    options: options,
                    playing: playing?.release.infoHash,
                    failed: _search.found == null
                        ? status?.failed ?? const {}
                        : const {},
                  ),
                ),
              ),
              SizedBox(height: gap),
              DialogActions(
                children: [
                  SButton.ghost(label: 'Cancel', onPressed: widget.onClose),
                  Focus(
                    focusNode: _stream,
                    includeSemantics: false,
                    child: SButton.primary(
                      label: 'Stream this torrent',
                      icon: Icons.play_arrow_rounded,
                      onPressed:
                          selected == null ||
                              selected.release.infoHash ==
                                  playing?.release.infoHash
                          ? null
                          : () => widget.onSwitch(selected, _search.found),
                    ),
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}
