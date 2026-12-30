import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../torrents/models.dart';
import '../torrents/resolution_models.dart';
import 'models.dart';
import 'notifier.dart';
import 'planner.dart';

final _log = Logger('sentorr.library.changes');

/// Moves [entry]'s download to [torrent]; see [ReplaceDownload].
typedef ChangeTorrent = Future<void> Function(
  LibraryEntry entry,
  TorrentCandidate torrent, {
  required CancelToken cancel,
  void Function()? onCommit,
});

final changeTorrentProvider = Provider<ChangeTorrent>(
  (ref) =>
      (entry, torrent, {required cancel, onCommit}) => ref
          .read(downloadPlannerProvider)
          .changeTorrent(entry, torrent, cancel: cancel, onCommit: onCommit),
);

/// Why [LibraryEntry]'s torrent can't be changed now; null when it can.
final changeRefusalProvider = Provider<String? Function(LibraryEntry entry)>(
  (ref) =>
      (entry) => ref.read(downloadPlannerProvider).whyNotReplaceable(entry),
);

/// A download being moved to the torrent the viewer picked.
class TorrentChange {
  const TorrentChange(this.entry, this.torrent, {this.cancel});

  /// The download as it was, which carries on until the new torrent sends.
  final LibraryEntry entry;
  final TorrentRelease torrent;

  /// Null once the old download is on its way out.
  final void Function()? cancel;
}

/// Downloads changing torrent, by item id, one change each.
final torrentChangesProvider =
    NotifierProvider<TorrentChanges, Map<String, TorrentChange>>(
      TorrentChanges.new,
    );

class TorrentChanges extends Notifier<Map<String, TorrentChange>> {
  final _tokens = <CancelToken>{};

  @override
  Map<String, TorrentChange> build() {
    ref.onDispose(() {
      for (final token in _tokens) {
        token.cancel('Torrent changes disposed');
      }
    });
    // Nothing to replace once the viewer cancels the download itself.
    ref.listen(libraryProvider, (_, _) {
      final library = ref.read(libraryProvider.notifier);
      for (final change in state.values.toList()) {
        if (!change.entry.sameFile(library.entry(change.entry.id))) {
          change.cancel?.call();
        }
      }
    });
    return const {};
  }

  /// Completes once [entry] downloads from [torrent], or the change was
  /// cancelled. Throws when it can't be changed; the download then stays.
  Future<void> change(LibraryEntry entry, TorrentCandidate torrent) async {
    final id = entry.id;
    if (state.containsKey(id)) {
      throw const DownloadPlanException(
        'It is already being moved to another torrent.',
      );
    }
    final cancel = CancelToken();
    _tokens.add(cancel);
    state = {
      ...state,
      id: TorrentChange(entry, torrent.release, cancel: cancel.cancel),
    };
    try {
      await ref.read(changeTorrentProvider)(
        entry,
        torrent,
        cancel: cancel,
        onCommit: () {
          if (ref.mounted) {
            state = {...state, id: TorrentChange(entry, torrent.release)};
          }
        },
      );
    } on Object catch (error) {
      if (cancel.isCancelled) {
        _log.info('Stopped changing the torrent of ${entry.item}');
        return;
      }
      _log.info(
        'Could not change ${entry.item} to ${torrent.release.name}: $error',
      );
      rethrow;
    } finally {
      _tokens.remove(cancel);
      if (ref.mounted) state = {...state}..remove(id);
    }
  }
}
