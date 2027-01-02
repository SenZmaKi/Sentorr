import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';

import '../../../player/models.dart';
import '../../../player/torrent_search.dart';
import '../../../torrents/filters.dart';
import '../../../torrents/resolution_models.dart';
import '../../components/buttons.dart';
import '../../components/inputs.dart';
import '../../components/remote/remote.dart';
import '../../shared/theme/theme.dart';
import '../launch/launch_states.dart';
import 'torrent_picker.dart';

/// Searches for [item]'s torrents, also under another title, and holds
/// which one is selected.
class TorrentSearchController extends ChangeNotifier {
  TorrentSearchController(this.item, this._find)
    : title = TextEditingController(text: item.series?.title ?? item.name);

  final PlaybackItem item;
  final TorrentSearch _find;
  final TextEditingController title;
  CancelToken? _cancel;
  bool _disposed = false;

  /// What the last search from here found; null before any.
  TorrentResolution? found;
  bool searching = false;
  Object? error;
  TorrentCandidate? selected;

  /// The title last searched under; null for the item's own.
  String? _query;

  /// [selected] while [options] still list it under [filters]: what is not
  /// on screen must not be used.
  TorrentCandidate? visible(
    TorrentFilters filters,
    TorrentResolution? options,
  ) => options == null
      ? null
      : filters
            .apply(options.candidates)
            .where((c) => identical(c, selected))
            .firstOrNull;

  void select(TorrentCandidate torrent) {
    selected = torrent;
    notifyListeners();
  }

  Future<void> retry() => search(_query);

  Future<void> search(String? title) async {
    _cancel?.cancel();
    final cancel = _cancel = CancelToken();
    searching = true;
    error = null;
    _query = title;
    // Its list is going; nothing on screen would say what it was.
    selected = null;
    notifyListeners();
    final name = title?.trim();
    try {
      final result = await _find(
        item,
        title: name == null || name.isEmpty ? null : name,
        cancel: cancel,
      );
      if (_disposed || cancel != _cancel) return;
      found = result;
    } catch (failure) {
      if (_disposed ||
          cancel != _cancel ||
          (failure is DioException && CancelToken.isCancel(failure))) {
        return;
      }
      error = failure;
    }
    searching = false;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _cancel?.cancel();
    title.dispose();
    super.dispose();
  }
}

/// What [search] is doing or found: progress, a failure to try again, a
/// miss to search under another title, or the torrents to pick from.
class TorrentSearchView extends StatelessWidget {
  const TorrentSearchView({
    super.key,
    required this.search,
    required this.options,
    this.playing,
    this.current,
    this.failed = const {},
    this.onChosen,
    this.condensed = false,
    this.trailing,
  });

  final TorrentSearchController search;

  /// Told once the viewer picks a torrent, e.g. to send a remote's focus on
  /// to the button that uses it.
  final VoidCallback? onChosen;

  /// What to pick from, e.g. a list from before any search here.
  final TorrentResolution? options;

  /// See [TorrentPicker].
  final String? playing, current;
  final Set<String> failed;
  final bool condensed;
  final Widget? trailing;

  void _search(String title) => unawaited(search.search(title));

  @override
  Widget build(BuildContext context) {
    if (search.searching) {
      return Align(
        alignment: Alignment.topLeft,
        heightFactor: 1,
        child: LaunchSearching(searchText: search.title.text),
      );
    }
    final options = this.options;
    if (search.error case final error?) {
      final failure = Row(
        spacing: Space.s12,
        children: [
          Expanded(child: LaunchFailure(error: error)),
          InitialFocus(
            child: SButton(
              label: 'Try again',
              icon: Icons.refresh_rounded,
              onPressed: () => unawaited(search.retry()),
            ),
          ),
        ],
      );
      // An earlier list still stands, with its own search field.
      if (options != null && options.candidates.isNotEmpty) {
        return Column(
          spacing: Space.s12,
          children: [
            failure,
            Expanded(child: _picker(options)),
          ],
        );
      }
      return SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: Space.s16,
          children: [
            failure,
            STextField(
              controller: search.title,
              prefixIcon: Icons.search,
              hint: 'Search under another title',
              semanticLabel: 'Title to search for',
              textInputAction: TextInputAction.search,
              onSubmitted: _search,
            ),
          ],
        ),
      );
    }
    if (options == null) return const SizedBox.shrink();
    if (options.candidates.isEmpty) {
      return SingleChildScrollView(
        child: LaunchMiss(
          resolution: options,
          controller: search.title,
          onSearch: () => _search(search.title.text),
        ),
      );
    }
    return _picker(options);
  }

  Widget _picker(TorrentResolution options) => TorrentPicker(
    candidates: options.candidates,
    selected: search.selected,
    onSelected: (torrent) {
      search.select(torrent);
      onChosen?.call();
    },
    playing: playing,
    current: current,
    failed: failed,
    condensed: condensed,
    trailing: trailing,
    title: search.title,
    onSearch: _search,
  );
}
