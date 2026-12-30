import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../downloads/manager.dart';
import '../downloads/models.dart';
import '../shared/net/online.dart';
import 'file_use.dart';
import 'models.dart';
import 'notifier.dart';
import 'planner.dart';
import 'torrent_changes.dart';

final _log = Logger('sentorr.library.stalls');

/// Tries another torrent for [entry]; see [ReplaceDownload].
typedef ReplaceStalled = Future<bool> Function(
  LibraryEntry entry, {
  required Set<String> tried,
  required bool Function() stalled,
});

final replaceStalledProvider = Provider<ReplaceStalled>(
  (ref) =>
      (entry, {required tried, required stalled}) => ref
          .read(downloadPlannerProvider)
          .replaceStalled(entry, tried: tried, stalled: stalled),
);

/// Bootstrap starts it once the download queue is restored.
final downloadStallsProvider = Provider<DownloadStalls>((ref) {
  final stalls = DownloadStalls(ref);
  ref.onDispose(stalls.dispose);
  return stalls;
});

/// Finds running downloads whose torrent sends nothing and moves them to one
/// that does, as playback does when a stream won't start. Downloads well
/// under way are left alone: their seeders may return, and switching would
/// throw away what is already here.
class DownloadStalls {
  DownloadStalls(this._ref, {this.now = DateTime.now});
  final Ref _ref;
  final DateTime Function() now;

  static const interval = Duration(seconds: 15);
  static const stallAfter = Duration(minutes: 3);

  /// How long a download with nothing better to move to is left in peace.
  static const restFor = Duration(minutes: 30);
  static const replaceableProgress = 0.05;

  final _quiet = <String, ({int bytes, DateTime since})>{};
  final _resting = <String, DateTime>{};

  /// Torrents tried for each item, so replacements never go in circles.
  final _tried = <String, Set<String>>{};
  Timer? _timer;
  DateTime? _checked;
  bool _replacing = false, _disposed = false;

  /// The connection was lost while a replacement was being looked for.
  bool _interrupted = false;

  void start() => _timer ??= Timer.periodic(interval, (_) => check());

  /// Notes progress and handles the first download found stalled.
  Future<void> check() async {
    final time = now();
    // Asleep or suspended: nothing could arrive meanwhile.
    final gap = _checked == null ? Duration.zero : time.difference(_checked!);
    _checked = time;
    if (gap > interval * 4) _quiet.clear();
    final items = _ref.read(downloadQueueProvider).items;
    final running = {
      for (final d in items)
        if (d.status == DownloadStatus.downloading && !d.isDone) d.id: d,
    };
    _quiet.removeWhere((id, _) => !running.containsKey(id));
    _resting.removeWhere((_, until) => !time.isBefore(until));
    for (final d in running.values) {
      if (_quiet[d.id]?.bytes != d.downloadedBytes ||
          d.downloadBytesPerSecond > 0) {
        _quiet[d.id] = (bytes: d.downloadedBytes, since: time);
      }
    }
    if (!await _connected(running.values, time) || _replacing) return;
    for (final entry in _ref.read(libraryProvider)) {
      if (!_stalled(entry) ||
          _resting.containsKey(entry.id) ||
          fileInUse(_ref, entry) != null) {
        continue;
      }
      _replacing = true;
      try {
        await _replace(entry);
      } finally {
        _replacing = false;
      }
      return;
    }
  }

  /// Whether the silence can be blamed on torrents. Being offline is noticed
  /// elsewhere only when a request fails, so silent downloads ask, and any
  /// outage starts their wait over: seeders need time to come back too.
  Future<bool> _connected(Iterable<DownloadItem> running, DateTime time) async {
    final resting = {
      for (final e in _ref.read(libraryProvider))
        if (_resting.containsKey(e.id)) e.downloadId,
    };
    final silent = running.any(
      (d) =>
          d.progress < replaceableProgress &&
          !resting.contains(d.id) &&
          time.difference(_quiet[d.id]?.since ?? time) >= interval,
    );
    if (!silent) return true;
    await _ref.read(onlineProvider.notifier).check();
    if (_disposed) return false;
    if (_ref.read(onlineProvider)) return true;
    _quiet.clear();
    _interrupted = true;
    return false;
  }

  bool _stalled(LibraryEntry entry) {
    final quiet = _quiet[entry.downloadId];
    if (_disposed ||
        quiet == null ||
        // The viewer picked another torrent for it already.
        _ref.read(torrentChangesProvider).containsKey(entry.id) ||
        now().difference(quiet.since) < stallAfter ||
        !entry.sameFile(_ref.read(libraryProvider.notifier).entry(entry.id))) {
      return false;
    }
    final download = _ref
        .read(downloadQueueProvider)
        .items
        .where((d) => d.id == entry.downloadId)
        .firstOrNull;
    return download != null &&
        download.status == DownloadStatus.downloading &&
        download.downloadBytesPerSecond == 0 &&
        download.downloadedBytes == quiet.bytes &&
        download.progress < replaceableProgress;
  }

  Future<void> _replace(LibraryEntry entry) async {
    _log.info(
      '${entry.item} received nothing for ${stallAfter.inMinutes}m from '
      '${entry.release.name}; looking for another torrent',
    );
    final tried = _tried.putIfAbsent(entry.id, () => {});
    final before = {...tried};
    _interrupted = false;
    var replaced = false;
    try {
      replaced = await _ref.read(replaceStalledProvider)(
        entry,
        tried: tried,
        stalled: () => _stalled(entry),
      );
    } on Object catch (error, stack) {
      _log.warning('Could not replace stalled ${entry.item}', error, stack);
    }
    if (replaced || _disposed) return;
    await _ref.read(onlineProvider.notifier).check();
    if (_disposed) return;
    if (_interrupted || !_ref.read(onlineProvider)) {
      // The torrents tried meanwhile never had a chance.
      _log.info('Lost the connection while replacing ${entry.item}');
      tried
        ..clear()
        ..addAll(before);
      _quiet.clear();
      return;
    }
    _log.info('Leaving ${entry.item} on its torrent');
    _resting[entry.id] = now().add(restFor);
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
  }
}
