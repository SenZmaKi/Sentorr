import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../player/models.dart';
import '../../../player/stream/torrent_playback.dart';
import '../../../player/torrent_search.dart';
import '../../../torrents/resolution_models.dart';
import '../../components/buttons.dart';
import '../../components/dialog_actions.dart';
import '../../components/section_header.dart';
import '../../shared/theme/theme.dart';
import '../launch/launch_states.dart';
import '../torrent_picker/torrent_picker.dart';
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
  late final _title = TextEditingController(
    text: widget.item.series?.title ?? widget.item.name,
  );
  final _pickerKey = GlobalKey<TorrentPickerState>();
  final _cancelFocus = FocusNode(debugLabel: 'TorrentsPanelCancel');
  final _switchFocus = FocusNode(debugLabel: 'TorrentsPanelSwitch');
  CancelToken? _cancel;
  TorrentCandidate? _selected;

  /// A search run from here; replaces the stream's list while set.
  TorrentResolution? _searched;
  bool _searching = false;
  Object? _error;

  @override
  void initState() {
    super.initState();
    // An item opened from a remembered torrent has no list to offer yet.
    if (widget.status.value?.options == null) _search(null);
  }

  @override
  void dispose() {
    _cancel?.cancel();
    _title.dispose();
    _cancelFocus.dispose();
    _switchFocus.dispose();
    super.dispose();
  }

  Future<void> _search(String? title) async {
    _cancel?.cancel();
    final cancel = _cancel = CancelToken();
    setState(() {
      _searching = true;
      _error = null;
    });
    final name = title?.trim();
    try {
      final found = await ref.read(torrentSearchProvider)(
        widget.item,
        title: name == null || name.isEmpty ? null : name,
        cancel: cancel,
      );
      if (!mounted || cancel != _cancel) return;
      setState(() {
        _searched = found;
        _searching = false;
        _selected = null;
      });
    } catch (error) {
      if (!mounted ||
          cancel != _cancel ||
          (error is DioException && CancelToken.isCancel(error))) {
        return;
      }
      setState(() {
        _error = error;
        _searching = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final dense = context.playerLayout.handheld;
    final gap = dense ? Space.s8 : Space.s16;
    // Sized by the player's panel slot.
    return PlayerMenuSurface(
      padding: EdgeInsets.all(dense ? Space.s12 : Space.s16),
      child: ValueListenableBuilder(
        valueListenable: widget.status,
        builder: (context, status, _) {
          final options = _searched ?? status?.options;
          final playing = status?.stage == StreamStage.streaming
              ? status?.torrent
              : null;
          final selected = _selected;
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
              Expanded(child: _body(status, options)),
              SizedBox(height: gap),
              DialogActions(
                children: [
                  Focus(
                    canRequestFocus: false,
                    skipTraversal: true,
                    onKeyEvent: (_, event) {
                      if (event is KeyDownEvent) {
                        if (event.logicalKey == LogicalKeyboardKey.arrowLeft &&
                            _pickerKey.currentState?.focusVisibleTorrent() ==
                                true) {
                          return KeyEventResult.handled;
                        }
                        if (event.logicalKey == LogicalKeyboardKey.arrowRight &&
                            _switchFocus.canRequestFocus) {
                          _switchFocus.requestFocus();
                          return KeyEventResult.handled;
                        }
                      }
                      return KeyEventResult.ignored;
                    },
                    child: SButton.ghost(
                      label: 'Cancel',
                      focusNode: _cancelFocus,
                      onPressed: widget.onClose,
                    ),
                  ),
                  Focus(
                    canRequestFocus: false,
                    skipTraversal: true,
                    onKeyEvent: (_, event) {
                      if (event is KeyDownEvent &&
                          event.logicalKey == LogicalKeyboardKey.arrowLeft &&
                          _cancelFocus.canRequestFocus) {
                        _cancelFocus.requestFocus();
                        return KeyEventResult.handled;
                      }
                      return KeyEventResult.ignored;
                    },
                    child: SButton.primary(
                      label: 'Stream this torrent',
                      icon: Icons.play_arrow_rounded,
                      focusNode: _switchFocus,
                      onPressed:
                          selected == null ||
                              selected.release.infoHash ==
                                  playing?.release.infoHash
                          ? null
                          : () => widget.onSwitch(selected, _searched),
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

  Widget _body(StreamStatus? status, TorrentResolution? options) {
    if (_searching) {
      return Align(
        alignment: Alignment.topLeft,
        child: LaunchSearching(searchText: _title.text),
      );
    }
    if (_error case final error?) {
      return Align(
        alignment: Alignment.topLeft,
        child: LaunchFailure(error: error),
      );
    }
    if (options == null) return const SizedBox.shrink();
    if (options.candidates.isEmpty) {
      return SingleChildScrollView(
        child: LaunchMiss(
          resolution: options,
          controller: _title,
          onSearch: () => unawaited(_search(_title.text)),
        ),
      );
    }
    return TorrentPicker(
      key: _pickerKey,
      candidates: options.candidates,
      selected: _selected,
      onSelected: (c) => setState(() => _selected = c),
      playing: status?.stage == StreamStage.streaming
          ? status?.torrent?.release.infoHash
          : null,
      failed: _searched == null ? status?.failed ?? const {} : const {},
      title: _title,
      onSearch: (title) => unawaited(_search(title)),
      onJumpToActions: () {
        if (_selected != null &&
            _selected?.release.infoHash != status?.torrent?.release.infoHash &&
            _switchFocus.canRequestFocus) {
          _switchFocus.requestFocus();
        } else {
          _cancelFocus.requestFocus();
        }
      },
    );
  }
}
