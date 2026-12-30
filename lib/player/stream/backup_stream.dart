import 'dart:async';
import 'dart:math';

import 'package:logging/logging.dart';

import '../../torrents/resolution_models.dart';
import '../models.dart';
import 'prepared_stream.dart';

final _log = Logger('sentorr.player.stream');

/// A starting torrent as the backup race sees it. [settled] ends the race;
/// [waiting] is false while the player wants nothing more for now.
typedef StreamStart = ({
  bool settled,
  bool waiting,
  int receivedBytes,
  int bytesPerSecond,
});

/// Watches one torrent start. When it is slow, prepares the next one beside
/// it and lets whichever delivers first play: a seeder count, even a live
/// one, does not say whether those seeders will send anything.
class BackupStream {
  BackupStream({
    required this.item,
    required this.prepared,
    required this.start,
    required this.findNext,
    required this.onTrying,
    required this.takeOver,
    this.grace = defaultGrace,
    Duration interval = const Duration(milliseconds: 500),
  }) {
    _timer = Timer.periodic(interval, (_) => _check());
  }

  final PlaybackItem item;
  final PreparedStreams prepared;
  final StreamStart Function() start;

  /// The best torrent not yet tried besides these info hashes, or null.
  final Future<TorrentCandidate?> Function(Set<String> tried) findNext;
  final void Function(TorrentCandidate? backup) onTrying;
  final void Function(TorrentCandidate backup) takeOver;
  final Duration grace;

  /// Most torrents start within three seconds.
  static const defaultGrace = Duration(seconds: 8);

  /// Backups tried beside one slow torrent; each costs peers and bandwidth.
  static const maxBackups = 2;

  /// A torrent this fast is about to start, e.g. one with large pieces.
  static const healthyBytesPerSecond = 512 * 1024;

  /// Verified video that proves a backup delivers.
  static const enoughBytes = 4 * 1024 * 1024;

  final _clock = Stopwatch()..start();
  final _tried = <String>{};
  late final Timer _timer;
  PendingStream? _pending;
  bool _searching = false, _stopped = false;

  /// The torrent being prepared; null when none is, or it failed.
  TorrentCandidate? get candidate => switch (_pending) {
    final pending? when prepared.holds(pending) => pending.candidate,
    _ => null,
  };

  void _check() {
    final now = start();
    if (now.settled) {
      if (candidate case final backup?) {
        _log.info(
          'First torrent started after ${_clock.elapsed.inSeconds}s; '
          'dropping backup ${backup.release.name}',
        );
      }
      discard();
      onTrying(null);
      return;
    }
    if (!now.waiting || _clock.elapsed < grace) return;
    final backup = candidate;
    if (backup == null) {
      if (_pending != null) {
        _pending = null;
        onTrying(null);
      }
      if (now.bytesPerSecond < healthyBytesPerSecond) unawaited(_prepare());
      return;
    }
    final progress = _pending!.progress;
    final file = progress?.selectedFile;
    if (progress == null || file == null) return;
    final ready = progress.selectedBytes;
    if (ready >= min(enoughBytes, file.length) && ready > now.receivedBytes) {
      _log.info(
        'Backup ${backup.release.name} has $ready bytes while the first '
        'torrent has ${now.receivedBytes} after ${_clock.elapsed.inSeconds}s; '
        'switching',
      );
      stop();
      takeOver(backup);
    }
  }

  Future<void> _prepare() async {
    if (_searching || _tried.length >= maxBackups) return;
    _searching = true;
    try {
      final next = await findNext(_tried);
      if (_stopped) return;
      if (next == null) {
        _log.info('Slow start, but no other torrent to try for $item');
        stop();
        return;
      }
      _tried.add(next.release.infoHash);
      _log.info(
        'Nothing playing after ${_clock.elapsed.inSeconds}s; '
        'also trying ${next.release.name}',
      );
      prepared.start(item, next, lifetime: const Duration(minutes: 2));
      _pending = prepared.pending;
      onTrying(next);
    } on Object catch (error) {
      if (_stopped) return;
      _log.info('No backup torrent for $item: $error');
      stop();
    } finally {
      _searching = false;
    }
  }

  /// Ends the race, leaving a prepared backup for playback to take.
  void stop() {
    _stopped = true;
    _timer.cancel();
  }

  /// Ends the race and closes the backup unless playback already took it.
  void discard() {
    stop();
    if (_pending case final pending?) prepared.discard(pending);
    _pending = null;
  }
}
