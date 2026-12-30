import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:logging/logging.dart';
import 'package:torrent_stream/torrent_stream.dart';

import '../../torrents/models.dart';
import '../../torrents/resolution_models.dart';
import '../models.dart';
import 'file_choice.dart';
import 'parked_stream.dart';

final _log = Logger('sentorr.player.stream');

/// A countdown's preparation, whose session can be handed to the player even
/// before metadata is ready. It never opens or creates a media player.
class PendingStream {
  PendingStream({
    required this.item,
    required this.candidate,
    required TorrentEngine engine,
    required Future<TorrentStreamConfig> Function(TorrentRelease) configFor,
    required Future<Uint8List> Function(TorrentRelease, CancelToken)
    fetchMetadata,
    this.onClaim,
  }) {
    ready = _prepare(engine, configFor, fetchMetadata);
    unawaited(ready.then<void>((_) {}, onError: (Object _) {}));
  }
  final PlaybackItem item;
  final TorrentCandidate candidate;
  final cancel = CancelToken();
  late final Future<ParkedStream> ready;
  TorrentStreamSession? _session;

  /// How the torrent is doing so far; null before its session opens.
  TorrentStreamState? get progress => _session?.state;
  Future<void>? _closed;

  /// Runs once playback takes the session, e.g. to mark its kept torrent
  /// watched: a preparation that never plays must not displace others.
  final Future<void> Function(TorrentRelease, TorrentStreamConfig)? onClaim;

  /// Playback took the session; failures leave playback unaffected.
  Future<void> claimed() async {
    final session = _session;
    if (session == null || onClaim == null) return;
    try {
      await onClaim!(candidate.release, session.config);
    } on Object catch (error, stack) {
      _log.warning('Could not record the prepared torrent', error, stack);
    }
  }

  Future<ParkedStream> _prepare(
    TorrentEngine engine,
    Future<TorrentStreamConfig> Function(TorrentRelease) configFor,
    Future<Uint8List> Function(TorrentRelease, CancelToken) fetchMetadata,
  ) async {
    final release = candidate.release;
    try {
      final values = await Future.wait<Object>([
        configFor(release),
        fetchMetadata(release, cancel),
        engine.start().then((_) => true),
      ]);
      if (cancel.isCancelled) throw cancel.cancelError!;
      final session = _session = TorrentStreamSession(
        engine: engine,
        config: values[0] as TorrentStreamConfig,
      );
      final files = await session.open(
        TorrentSource.metadata(
          values[1] as Uint8List,
          expectedInfoHash: release.infoHash,
          trackers: release.trackers,
        ),
      );
      if (cancel.isCancelled) throw cancel.cancelError!;
      final file = playableFile(
        files,
        item,
        pack: candidate.requiresFileSelection,
        seriesPack: release.isSeriesPack,
        episodeMapping: release.episodeMapping,
      );
      if (file == null) {
        throw StateError('No playable file in the prepared torrent');
      }
      final stream = await session.prepareFile(file.index);
      if (cancel.isCancelled) throw cancel.cancelError!;
      // Start downloading the opening now; playback's first reads take
      // over from it.
      if (item.runtime case final runtime?) {
        await session.setMediaDuration(runtime);
      }
      await session.prefetchOpening();
      if (cancel.isCancelled) throw cancel.cancelError!;
      return ParkedStream(
        itemId: item.id,
        candidate: candidate,
        session: session,
        stream: stream,
      );
    } catch (_) {
      await close();
      rethrow;
    }
  }

  Future<void> close() {
    cancel.cancel();
    return _closed ??=
        _session?.close().catchError((Object error) {
          _log.warning('Could not close a prepared torrent', error);
        }) ??
        Future.value();
  }
}

/// One launch at a time. A successful take transfers cancellation ownership
/// to playback; changing or cancelling a launch releases the pending session.
class PreparedStreams {
  PreparedStreams({required this.create});
  final PendingStream Function(PlaybackItem, TorrentCandidate) create;
  PendingStream? _pending;
  Timer? _expiry;

  TorrentCandidate? candidateFor(String itemId) =>
      _pending?.item.id == itemId ? _pending?.candidate : null;

  PendingStream? get pending => _pending;

  /// Whether [pending] is still prepared, not taken, failed or replaced.
  bool holds(PendingStream pending) => identical(_pending, pending);

  void discard(PendingStream pending) {
    if (holds(pending)) clear();
  }

  void start(
    PlaybackItem item,
    TorrentCandidate candidate, {
    Duration lifetime = const Duration(minutes: 1),
  }) {
    final previous = _pending;
    if (previous != null &&
        previous.item.id == item.id &&
        previous.candidate.release.infoHash == candidate.release.infoHash) {
      return;
    }
    clear();
    final pending = _pending = create(item, candidate);
    unawaited(
      pending.ready.then<void>(
        (_) {},
        onError: (Object error) {
          if (!identical(_pending, pending)) return;
          if (!(error is DioException && CancelToken.isCancel(error)) &&
              !(error is TorrentStreamException &&
                  error.code == TorrentStreamErrorCode.cancelled)) {
            _log.info(
              'Preparing ${candidate.release.name} failed; '
              'playback will start it afresh: $error',
            );
          }
          clear();
        },
      ),
    );
    // Also bound an unclaimed handoff if the player fails to mount.
    _expiry = Timer(lifetime, clear);
  }

  PendingStream? take(String itemId, String hash) {
    final pending = _pending;
    if (pending == null) return null;
    if (pending.item.id != itemId ||
        pending.candidate.release.infoHash != hash) {
      clear();
      return null;
    }
    _pending = null;
    _expiry?.cancel();
    return pending;
  }

  void clear() {
    _expiry?.cancel();
    final pending = _pending;
    _pending = null;
    if (pending != null) unawaited(pending.close());
  }
}
