import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';
import 'package:torrent_stream/torrent_stream.dart';

import '../library/playback.dart';
import '../media/cached_media.dart';
import '../media/finder.dart';
import '../settings/notifier.dart';
import '../sync/shared_streams.dart';
import '../torrents/engine.dart';
import '../torrents/match.dart';
import 'engine.dart';
import 'lifecycle.dart';
import 'preparation.dart';
import 'stream/parked_stream.dart';
import 'stream/reusable_torrent.dart';
import 'stream/session_config.dart';
import 'torrent_lookup.dart';
import 'torrent_search.dart';

final _log = Logger('sentorr.player');

/// The engine with the app's torrents, settings and caches behind it.
PlaybackEngine createPlaybackEngine(Ref ref) => PlaybackEngine(
  savePreferences: (change) {
    unawaited(
      ref
          .read(settingsProvider.notifier)
          .update(
            (s) => s.copyWith(
              streaming: s.streaming.copyWith(
                playback: change(s.streaming.playback),
              ),
            ),
          )
          .catchError((Object error, StackTrace stack) {
            _log.warning('Could not save playback preferences', error, stack);
          }),
    );
  },
  bufferSettings: () => ref.read(settingsProvider).streaming,
  lifecycle: ref.read(playerLifecycleProvider),
  torrents: ref.read(torrentEngineProvider),
  configFor: (release) => sessionConfigFor(ref, release),
  find: (item, cancel) => ref.read(torrentSearchProvider)(item, cancel: cancel),
  fetchMetadata: (release, cancel) => streamMetadataFor(ref, release, cancel),
  offline: (item) => offlineSourceFor(ref, item),
  cached: (item) => ref.read(cachedPlaybackProvider)(item),
  peerLookup: ref.read(peerPlaybackProvider),
  discover: (item, cancel, {search = true}) => ref
      .read(mediaFinderProvider)
      .resolvePlayback(item, cancel, search: search),
  compromise: (torrent) {
    final preferences = torrentPreferencesFor(
      ref.read(settingsProvider).torrents,
    );
    final match = TorrentMatch.forCandidate(torrent, preferences);
    return match.exact
        ? null
        : match.concerns.map((c) => c.describe(preferences)).join(' ');
  },
  promptDelay: () {
    final torrents = ref.read(settingsProvider).torrents;
    return torrents.countDownToPlay ? torrents.autoActionDelay : null;
  },
  parked: ref.read(parkedStreamsProvider),
  prepared: ref.read(preparedStreamsProvider),
  share: (stream) => _share(ref, stream),
);

/// Offers [stream] to other devices and remembers a cached or kept one, so
/// it can play again without searching.
void _share(Ref ref, SharedStream stream) {
  ref.read(sharedStreamsProvider.notifier).register(stream);
  final session = stream.session;
  final source = session.source;
  final snapshot = session.engine.torrent(session.infoHash ?? '');
  if (source is! TorrentMetadataSource ||
      snapshot == null ||
      (snapshot.storage != TorrentStorage.cached &&
          snapshot.storage != TorrentStorage.kept)) {
    return;
  }
  final release = stream.candidate.release;
  unawaited(
    ref
        .read(torrentCacheProvider)
        .remember(
          stream.item.id,
          snapshot.savePath,
          ReusableTorrent.fromFile(
            release,
            stream.stream.file,
            item: stream.item,
          ),
          source.bytes,
          shared: snapshot.storage == TorrentStorage.kept,
        )
        .then((_) => pinCachedPlayback(ref, stream, snapshot.savePath))
        .catchError((Object error, StackTrace stack) {
          _log.warning('Could not remember the cached stream', error, stack);
        }),
  );
}

/// Applies buffer, volume and speed changes made outside the player, e.g.
/// in settings or by a reset, while it is open.
void followPlaybackSettings(Ref ref, PlaybackEngine engine) {
  ref.listen(
    settingsProvider.select(
      (s) => (
        s.streaming.playbackResumeBufferSeconds,
        s.streaming.playerForwardBufferMiB,
        s.streaming.playerBackwardBufferMiB,
        s.streaming.downloadAheadMinutes,
        s.streaming.limitDownloadAhead,
      ),
    ),
    (_, _) => unawaited(
      engine.streaming
          .updateBufferSettings(ref.read(settingsProvider).streaming)
          .catchError((Object error, StackTrace stack) {
            _log.warning('Could not update playback buffers', error, stack);
          }),
    ),
  );
  // The player's own changes already match, so they are not sent back.
  ref.listen(
    settingsProvider.select(
      (s) => (s.streaming.playback.volume, s.streaming.playback.speed),
    ),
    (_, next) {
      final (volume, speed) = next;
      void failed(Object error, StackTrace stack) =>
          _log.warning('Could not apply playback volume/speed', error, stack);
      if (engine.state.volume != volume) {
        unawaited(engine.player.setVolume(volume).catchError(failed));
      }
      if (engine.state.rate != speed) {
        unawaited(engine.player.setRate(speed).catchError(failed));
      }
    },
  );
}
