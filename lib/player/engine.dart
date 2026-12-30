import '../shared/cleanup.dart';
import '../settings/streaming_settings.dart';
import '../settings/playback_preferences.dart';

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:logging/logging.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import 'package:torrent_stream/torrent_stream.dart';

import '../ui/shared/android_tv.dart';

import '../torrents/resolution_models.dart';
import 'models.dart';
import 'preview/controller.dart';
import 'preview/availability.dart';
import '../sync/shared_streams.dart';
import 'cache_ranges.dart';
import 'buffering.dart';
import 'playback_event_feed.dart';
import 'playback_events.dart';
import 'stream/prepared_stream.dart';
import 'hot_restart.dart';
import 'lifecycle.dart';
import 'stream/offline_source.dart';
import 'stream/parked_stream.dart';
import 'stream/torrent_playback.dart';

export 'engine_provider.dart' show playbackEngineProvider;

final _log = Logger('sentorr.player');

/// The native player for one open session. Volume, speed and track choices
/// carry across queue items because the same player opens each of them.
/// Every item streams from a torrent through [streaming].
class PlaybackEngine {
  PlaybackEngine({
    required TorrentEngine torrents,
    required SessionConfig configFor,
    required TorrentFinder find,
    required MetadataFetcher fetchMetadata,
    PlayerLifecycle? lifecycle,
    OfflineLookup? offline,
    CachedLookup? cached,
    PeerLookup? peerLookup,
    PlaybackDiscovery? discover,
    ParkedStreams? parked,
    PreparedStreams? prepared,
    void Function(SharedStream)? share,
    StreamingSettings Function()? bufferSettings,
    this.savePreferences,
  }) : _videoConfiguration = _buildVideoConfiguration(
         bufferSettings?.call().videoDecoderMode ?? VideoDecoderMode.auto,
       ),
       player = Player(
         configuration: const PlayerConfiguration(
           title: 'Sentorr',
           bufferSize: 128 * 1024 * 1024,
           // Warnings too, for the playback event log.
           logLevel: MPVLogLevel.warn,
         ),
       ) {
    _lifecycle = lifecycle;
    _lifecycle?.register(dispose);
    _restartReady = PlayerHotRestart.register(player);
    streaming = TorrentPlayback(
      player: player,
      engine: torrents,
      configFor: configFor,
      find: find,
      fetchMetadata: fetchMetadata,
      offline: offline,
      cached: cached,
      peerLookup: peerLookup,
      discover: discover,
      parked: parked,
      prepared: prepared,
      share: share,
      bufferSettings: bufferSettings,
      saveSelection: (change) {
        final id = streaming.item?.id;
        if (id != null) savePreferences?.call((p) => p.updateItem(id, change));
      },
      outputReady: () async {
        await _preferencesReady;
        await video.platform.future;
      },
    );
    final preferences =
        bufferSettings?.call().playback ?? const PlaybackPreferences();
    _preferencesReady = Future.wait([
      _initializeVolume(preferences.volume),
      player.setRate(preferences.speed),
    ]);
    _errors = player.stream.error.listen(
      (error) => _log.warning('Playback error: $error'),
    );
    // libmpv's own error-level lines: demuxer and decoder failures that
    // never reach the error stream, e.g. an unsupported codec.
    _native = player.stream.log.listen((line) {
      if (line.level == 'error') {
        _log.info('mpv/${line.prefix}: ${line.text.trim()}');
      }
    });
    _unfeed = feedPlaybackEvents(events, player, buffering, streaming.status);
  }

  final void Function(PlaybackPreferences Function(PlaybackPreferences))?
  savePreferences;
  late final Future<void> _preferencesReady;

  Future<void> setRate(double speed) async {
    await player.setRate(speed);
    savePreferences?.call((p) => p.copyWith(speed: speed));
  }

  late final PreviewController previews = PreviewController(
    available: (target) => previewAvailableAt(streaming.status.value, target),
    source: () => streaming.previewSource,
    allowed: () => !player.state.buffering && !buffering.value,
  );
  final Player player;
  final buffering = PlaybackBuffering();

  /// What playback did lately, for stats for nerds and their recordings.
  final events = PlaybackEvents();
  late final Future<void> Function() _unfeed;
  late final cacheRanges = PlaybackCacheRanges.forPlayer(
    player,
    streaming.status,
  );
  late final PlayerLifecycle? _lifecycle;
  Future<void>? _disposal;
  Future<void> Function()? beforeDispose;
  void Function(Duration)? onSeeked;
  int _seekGeneration = 0;

  /// Changes as soon as a seek is requested, before its position arrives.
  int get seekGeneration => _seekGeneration;
  late final Future<void> _restartReady;
  late final TorrentPlayback streaming;
  final VideoControllerConfiguration _videoConfiguration;
  late final VideoController video = VideoController(
    player,
    configuration: _videoConfiguration,
  );

  /// The `vo` value this engine's [VideoController] was created with on Android.
  String? get configuredVo => _videoConfiguration.vo;

  static VideoControllerConfiguration _buildVideoConfiguration(
    VideoDecoderMode mode,
  ) {
    if (defaultTargetPlatform != TargetPlatform.android) {
      return const VideoControllerConfiguration();
    }
    final tv = isAndroidTvCached;
    final vo = mode.androidVoValue(isAndroidTv: tv);
    final hwdec = mode == VideoDecoderMode.auto && !tv
        ? null
        : mode.hwdecValue(isAndroidTv: tv);
    _log.info(
      'Android VideoController config: vo=${vo ?? 'default'}, '
      'hwdec=${hwdec ?? 'default'} (mode=${mode.name}, tv=$tv)',
    );
    return VideoControllerConfiguration(vo: vo, hwdec: hwdec);
  }

  String? _opened;
  Object? _openedRequest;
  String? _openedTorrent;
  PeerFile? _openedSource;
  late final StreamSubscription<String> _errors;
  late final StreamSubscription<PlayerLog> _native;

  PlayerState get state => player.state;
  PlayerStream get stream => player.stream;

  /// Streams [item] from [torrent], the release the viewer chose from
  /// [options], or the best one found for it, from [start] when given.
  Future<void> open(
    PlaybackItem item, {
    TorrentCandidate? torrent,
    TorrentResolution? options,
    Duration? start,
    PeerFile? source,
    Object? requestKey,
  }) async {
    final chosen = torrent?.release.infoHash.toLowerCase();
    // The same request again, but with a newly chosen torrent, still opens.
    if (item.id == _opened &&
        identical(requestKey, _openedRequest) &&
        chosen == _openedTorrent) {
      return;
    }
    _openedRequest = requestKey;
    _openedTorrent = chosen;
    _openedSource = source;
    cacheRanges.invalidate();
    _opened = item.id;
    events.opened({
      'itemId': item.id,
      'title': item.label,
    }, start ?? Duration.zero);
    _log.info('Opening $item${start == null ? '' : ' at ${_clock(start)}'}');
    await _restartReady;
    if (_disposal != null) return;
    await buffering.attach(player);
    if (_disposal != null) return;
    buffering.reset();
    await streaming.play(
      item,
      torrent: torrent,
      options: options,
      start: start,
      source: source,
    );
  }

  /// Opens [item] again after a failure, from the torrent it last used.
  Future<void> reopen(PlaybackItem item) {
    _log.info('Reopening $item');
    events.add('reopen', {'itemId': item.id});
    cacheRanges.invalidate();
    final torrent = streaming.status.value?.torrent;
    if (torrent != null && item.id == _opened) {
      return streaming.switchTo(torrent);
    }
    _opened = null;
    return open(
      item,
      source: _openedSource,
      requestKey: _openedRequest,
      start: streaming.resumePosition,
    );
  }

  /// Seeks through the torrent so obsolete reads are dropped first.
  Future<void> seek(Duration position) async {
    _seekGeneration++;
    cacheRanges.invalidate();
    events.seeking(player.state.position, position);
    await buffering.attach(player);
    buffering.beginSeek();
    try {
      await streaming.seek(position);
      onSeeked?.call(position);
      buffering.seekIssued();
    } catch (_) {
      buffering.reset();
      rethrow;
    }
  }

  /// One frame forward or back, pausing first as mpv does. A step stays
  /// within the buffered piece, so it skips the torrent's seek handling.
  Future<void> stepFrame({required bool forward}) async {
    buffering.reset();
    events.add('frame-step', {'forward': forward});
    final native = player.platform;
    if (native is! NativePlayer) return;
    await native.command([forward ? 'frame-step' : 'frame-back-step']);
  }

  /// Silences playback without a visible state change, for the moments
  /// before the player closes and stops it.
  Future<void> silence() async {
    final native = player.platform;
    if (native is NativePlayer) await native.setProperty('mute', 'yes');
  }

  /// Restart when past the opening seconds, as a Previous press would.
  bool get pastStart => player.state.position > const Duration(seconds: 3);

  Future<void> seekBy(Duration delta) {
    final s = player.state;
    final target = s.position + delta;
    return seek(
      target < Duration.zero
          ? Duration.zero
          : (s.duration > Duration.zero && target > s.duration
                ? s.duration
                : target),
    );
  }

  Future<void> _initializeVolume(double volume) async {
    final native = player.platform;
    if (native is NativePlayer) {
      await native.setProperty(
        'volume-max',
        PlaybackPreferences.maxVolume.toStringAsFixed(0),
      );
      final limit = await native.getProperty('volume-max');
      if (double.tryParse(limit) != PlaybackPreferences.maxVolume) {
        _log.warning('Could not set native volume limit: $limit');
      }
    }
    await player.setVolume(volume);
  }

  /// Volume is a percentage of the original level, up to 200%.
  Future<void> setVolume(double volume) async {
    final next = volume.clamp(0, PlaybackPreferences.maxVolume).toDouble();
    await player.setVolume(next);
    savePreferences?.call((p) => p.copyWith(volume: next));
  }

  Future<void> dispose() => _disposal ??= _dispose();

  Future<void> _dispose() => cleanupAll([
    () async => beforeDispose?.call(),
    previews.dispose,
    _errors.cancel,
    _native.cancel,
    _unfeed,
    streaming.park,
    buffering.close,
    cacheRanges.dispose,
    streaming.dispose,
    () => _restartReady,
    player.dispose,
    () => PlayerHotRestart.unregister(player),
    () => _lifecycle?.unregister(dispose),
  ]);
}

String _clock(Duration d) =>
    '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';
