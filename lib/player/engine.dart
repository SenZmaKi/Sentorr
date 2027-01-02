import '../shared/application_identity.dart';
import '../shared/cleanup.dart';
import '../settings/streaming_settings.dart';
import '../settings/playback_preferences.dart';

import 'dart:async';
import 'dart:io';

import 'package:logging/logging.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import 'package:torrent_stream/torrent_stream.dart';

import '../torrents/resolution_models.dart';
import 'models.dart';
import 'preview/controller.dart';
import 'preview/availability.dart';
import '../sync/shared_streams.dart';
import 'cache_ranges.dart';
import 'buffering.dart';
import 'playback_event_feed.dart';
import 'playback_events.dart';
import 'playback_intent.dart';
import 'stream/prepared_stream.dart';
import 'hot_restart.dart';
import 'lifecycle.dart';
import 'picture.dart';
import 'sound.dart';
import 'stream/offline_source.dart';
import 'stream/parked_stream.dart';
import 'stream/torrent_playback.dart';
import 'subtitle_rendering.dart';
import 'track_delay.dart';
import 'video_compatibility.dart';
import 'volume.dart';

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
    Compromise? compromise,
    Duration? Function()? promptDelay,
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
  }) : player = Player(
         configuration: PlayerConfiguration(
           title: ApplicationIdentity.name,
           // Only to give libass the app's font, before Android's own.
           // SubtitleRendering decides what it draws.
           libass: Platform.isAndroid,
           libassAndroidFont: 'assets/fonts/Inter-Regular.ttf',
           libassAndroidFontName: 'Inter',
           bufferSize: 128 * 1024 * 1024,
           // Warnings too, for the playback event log.
           logLevel: MPVLogLevel.warn,
         ),
       ) {
    _settings = bufferSettings;
    _initialVideoCompatibility =
        bufferSettings?.call().videoCompatibility ?? const VideoCompatibility();
    _lifecycle = lifecycle;
    _lifecycle?.register(dispose);
    _restartReady = PlayerHotRestart.register(player);
    streaming = TorrentPlayback(
      player: player,
      engine: torrents,
      configFor: configFor,
      find: find,
      compromise: compromise,
      promptDelay: promptDelay,
      fetchMetadata: fetchMetadata,
      offline: offline,
      cached: cached,
      peerLookup: peerLookup,
      discover: discover,
      parked: parked,
      prepared: prepared,
      share: share,
      bufferSettings: bufferSettings,
      videoReconfiguring: () => _compatibility?.switching ?? false,
      saveSelection: (change) {
        final id = streaming.item?.id;
        if (id != null) savePreferences?.call((p) => p.updateItem(id, change));
      },
      outputReady: () async {
        await _preferencesReady;
        await _videoPipeline.ready;
      },
    );
    subtitleRendering = SubtitleRendering(
      player,
      streaming.subtitles,
      direct: () =>
          _compatibility?.isDirect ??
          _initialVideoCompatibility.resolve().isDirect,
      renderer: () =>
          bufferSettings?.call().subtitleRenderer ?? SubtitleRenderer.auto,
      style: () =>
          bufferSettings?.call().subtitleStyle ?? const SubtitleStyle(),
    );
    intent = PlaybackIntent(player, streaming);
    final preferences =
        bufferSettings?.call().playback ?? const PlaybackPreferences();
    volume = PlaybackVolume(player, preferences, savePreferences);
    delay = TrackDelay(
      player,
      streaming.status,
      saved: (file) => bufferSettings?.call().playback.delays[file],
      remember: (file, delays) =>
          savePreferences?.call((p) => p.withDelays(file, delays)),
    );
    picture = PlaybackPicture(
      streaming.status,
      titleId: () => streaming.item?.titleId,
      settings: preferences.picture,
      save: savePreferences,
      onDeinterlacing: () => _compatibility?.updateDeinterlacing(),
    );
    sound = PlaybackSound(player, preferences.sound, savePreferences);
    _preferencesReady = Future.wait([
      volume.initialize(preferences.volume),
      player.setRate(preferences.speed),
    ]).then((_) => sound.initialize());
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
    // Not the player's own flag, which a pause can leave on.
    allowed: () => !buffering.value,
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

  /// Whether the viewer wants playback running; play and pause through it.
  late final PlaybackIntent intent;
  late final PlaybackVolume volume;
  late final TrackDelay delay;
  late final PlaybackPicture picture;
  late final PlaybackSound sound;

  /// Who draws the subtitles, the app or mpv.
  late final SubtitleRendering subtitleRendering;
  late final StreamingSettings Function()? _settings;
  late final VideoCompatibility _initialVideoCompatibility;
  VideoCompatibilityController? _compatibility;
  VideoCompatibilityController get _videoPipeline =>
      _compatibility ??= VideoCompatibilityController(
        player,
        _initialVideoCompatibility,
        shouldResume: () => intent.wanted && intent.allowed(),
        preferred: preferredVideoCompatibility,
        releaseName: () => streaming.status.value?.torrent?.release.name,
        deinterlacing: () => picture.deinterlacing,
        onConfigured: () => subtitleRendering.update(),
      );
  VideoController get video => _videoPipeline.video;

  VideoCompatibility get currentVideoCompatibility =>
      _compatibility?.selected ?? _initialVideoCompatibility.normalized();

  /// The open video's format, null while unknown.
  VideoFormat? get videoFormat => _compatibility?.format;

  /// Whether the open video could not use its chosen configuration.
  bool get usingVideoFallback => _compatibility?.usingFallback ?? false;

  VideoCompatibility preferredVideoCompatibility(VideoFormat? format) =>
      _settings?.call().videoCompatibilityFor(format) ??
      _initialVideoCompatibility;

  bool get videoCompatibilityNeedsRecovery =>
      _compatibility?.needsRecovery ?? false;

  bool get supportsFrameCapture =>
      _compatibility?.supportsFrameCapture ??
      !currentVideoCompatibility.resolve().isDirect;

  Future<VideoDecoderMode?> activeVideoDecoder() async =>
      await _compatibility?.activeDecoder();

  Future<void> updateVideoCompatibility(VideoCompatibility config) async {
    if (_disposal != null) throw StateError('The video player is closed');
    await _videoPipeline.apply(config);
  }

  String? _opened;
  Object? _openedRequest;
  String? _openedTorrent;
  OfflineSource? _openedSource;
  late final StreamSubscription<String> _errors;
  late final StreamSubscription<PlayerLog> _native;

  PlayerState get state => player.state;
  PlayerStream get stream => player.stream;

  /// Streams [item] from [torrent], the release the viewer chose from
  /// [options], or the best one found for it, from [start] when given. See
  /// [TorrentPlayback.play] for [source] and [remembered].
  Future<void> open(
    PlaybackItem item, {
    TorrentCandidate? torrent,
    TorrentResolution? options,
    Duration? start,
    OfflineSource? source,
    bool pinSource = false,
    bool remembered = false,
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
      pinSource: pinSource,
      remembered: remembered,
    );
  }

  /// Takes what is open for [requestKey], so opening it does nothing.
  void claim(Object? requestKey) => _openedRequest = requestKey;

  /// Whether the picture at the current position is decoded and drawn, seen or
  /// not.
  Future<bool> holdsFrame() async =>
      await _compatibility?.holdsFrame() ?? false;

  /// Takes up this device's own sound and picture as they are set now, for
  /// changes made before anything followed them.
  void followSettings() {
    final now = _settings?.call().playback;
    if (now == null) return;
    if (state.volume != now.volume) {
      player.setVolume(now.volume).ignore();
    }
    sound.follow(now.sound).ignore();
    picture.sync(now.picture);
    subtitleRendering.update();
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
    await sound.stopPassthrough();
  }

  /// Volume is a percentage of the original level, up to 200%.
  Future<void> setVolume(double level) => volume.set(level);

  Future<void> dispose() => _disposal ??= _dispose();

  Future<void> _dispose() => cleanupAll([
    () async => beforeDispose?.call(),
    () async => _compatibility?.dispose(),
    previews.dispose,
    _errors.cancel,
    _native.cancel,
    _unfeed,
    streaming.park,
    buffering.close,
    cacheRanges.dispose,
    intent.dispose,
    delay.dispose,
    picture.dispose,
    sound.dispose,
    subtitleRendering.dispose,
    streaming.dispose,
    () => _restartReady,
    player.dispose,
    () => PlayerHotRestart.unregister(player),
    () => _lifecycle?.unregister(dispose),
  ]);
}

String _clock(Duration d) =>
    '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';
