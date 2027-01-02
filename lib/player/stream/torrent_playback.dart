import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:logging/logging.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path/path.dart' as p;
import 'package:torrent_stream/torrent_stream.dart';

import '../../torrents/models.dart';
import '../../library/file_damage.dart';
import '../../library/layout.dart';
import '../../library/subtitle_names.dart';
import '../../settings/streaming_settings.dart';
import '../../settings/playback_preferences.dart';
import '../../torrents/resolution_models.dart';
import '../models.dart';
import '../peer_recovery.dart';
import '../../sync/shared_streams.dart';
import 'backup_stream.dart';
import 'cleanup_queue.dart';
import 'download_ahead.dart';
import 'file_choice.dart';
import 'playback_errors.dart';
import 'media_kit_adapter.dart';
import 'offline_source.dart';
import 'parked_stream.dart';
import 'prepared_stream.dart';
import 'stream_status.dart';
import 'subtitles.dart';
import 'audio_tracks.dart';
import 'subtitle_files.dart';
import 'torrent_file_key.dart';

export 'stream_status.dart';

part 'torrent_playback_backup.dart';
part 'torrent_playback_lifecycle.dart';
part 'torrent_playback_loading.dart';
part 'torrent_playback_failures.dart';
part 'torrent_playback_peer_recovery.dart';
part 'torrent_playback_peer_subtitles.dart';
part 'torrent_playback_sources.dart';
part 'torrent_playback_stand_in.dart';

final _log = Logger('sentorr.player.stream');

/// One torrent session at a time, feeding [player]: resolve, open, pick the
/// item's file, prepare it and hand its endpoint to MediaKit. Starting
/// another item stops the player before its old endpoint goes away. When a
/// torrent fails to start, the next untried one follows after a pause the
/// viewer can use to choose instead.
class TorrentPlayback {
  TorrentPlayback({
    required Player player,
    required this.engine,
    required this.configFor,
    required this.find,
    required this.outputReady,
    required this.fetchMetadata,
    this.compromise,
    Duration? Function()? promptDelay,
    OfflineLookup? offline,
    CachedLookup? cached,
    this.peerLookup,
    this.discover,
    this.peerRecoveryPolicy = const PeerRecoveryPolicy(),
    this.peerStallGrace = const Duration(seconds: 10),
    Duration peerLossGrace = const Duration(seconds: 5),
    this.stopTimeout = const Duration(seconds: 5),
    ParkedStreams? parked,
    this.prepared,
    this.share,
    this.backupGrace = BackupStream.defaultGrace,
    StreamingSettings Function()? bufferSettings,
    bool Function()? videoReconfiguring,
    void Function(ItemPlaybackPreferences Function(ItemPlaybackPreferences))?
    saveSelection,
  }) : promptDelay = promptDelay ?? (() => switchDelay),
       parked = parked ?? ParkedStreams(),
       _peerLoss = PeerLoss(grace: peerLossGrace),
       offline = offline ?? ((_) => null),
       cached = cached ?? ((_) async => null),
       _player = player,
       _adapter = MediaKitTorrentAdapter(player, settings: bufferSettings) {
    audio = PlaybackAudio(
      player,
      saved: () => bufferSettings?.call().playback.items[_item?.id]?.audio,
      onChoose: (track) => saveSelection?.call((s) => s.copyWith(audio: track)),
      preferredLanguage: () => bufferSettings?.call().audioLanguage ?? '',
    );
    subtitles = PlaybackSubtitles(
      player,
      itemId: () => _item?.id,
      saved: () => bufferSettings?.call().playback.items[_item?.id],
      onChoose: ({subtitle, enabled}) => saveSelection?.call(
        (s) => s.copyWith(subtitle: subtitle, captionsEnabled: enabled),
      ),
      defaultEnabledForItem: () =>
          bufferSettings?.call().captionsEnabled ?? false,
      preferredLanguage: () => bufferSettings?.call().subtitleLanguage ?? '',
    );
    _watchPeer();
    _errors = PlaybackErrors(
      player: player,
      generation: () => _generation,
      opening: () =>
          _openingGeneration == _generation ||
          (videoReconfiguring?.call() ?? false),
      eligible: () => _local || _served != null,
      onFailure: unplayable,
    );
  }

  /// How long a prompt about the next torrent waits without a setting.
  static const switchDelay = Duration(seconds: 4);

  /// Automatic switches after each viewer choice; past them the viewer
  /// picks, rather than waiting through every torrent found.
  static const maxAutoSwitches = 3;

  /// Apply only buffering controls; language and caption defaults belong to
  /// future playback, preserving the current player's track choices.
  Future<void> updateBufferSettings(StreamingSettings settings) async {
    final minutes = settings.limitDownloadAhead
        ? settings.downloadAheadMinutes
        : 0;
    if (_downloadAhead case final ahead?) {
      ahead.setMinutes(minutes);
    } else {
      _session?.setDownloadAheadMinutes(minutes);
    }
    await updateBuffers();
  }

  /// Takes up how much to buffer as it is set now.
  Future<void> updateBuffers() => _adapter.updateBuffers();

  /// Lists subtitles saved beside the download that is playing; called again
  /// once more were saved.
  Future<void> showSavedSubtitles() async {
    final generation = _generation, video = status.value?.localFile;
    if (video == null || status.value?.peer != null) return;
    try {
      final saved = await subtitlesBeside(video);
      if (!_stale(generation)) subtitles.showSaved(video, saved);
    } on FileSystemException catch (error) {
      _log.info('Could not list subtitles beside $video: ${error.message}');
    }
  }

  final Player _player;
  final MediaKitTorrentAdapter _adapter;
  late final PlaybackSubtitles subtitles;
  late final PlaybackAudio audio;

  /// The app's torrent session; a download of the same torrent shares it.
  final TorrentEngine engine;
  final SessionConfig configFor;
  final TorrentFinder find;
  final MetadataFetcher fetchMetadata;

  /// Judges a torrent found without the viewer, e.g. for the next episode.
  final Compromise? compromise;

  /// How long the viewer gets to answer before a failed torrent's
  /// replacement, or a compromise, goes ahead; null to wait for the answer.
  final Duration? Function() promptDelay;

  /// Where a session waits, paused, after the player closes.
  final ParkedStreams parked;
  final PreparedStreams? prepared;
  final void Function(SharedStream)? share;
  PendingStream? _pendingPreparation;

  /// How long a torrent may take to start before another is tried too.
  final Duration backupGrace;
  BackupStream? _backup;

  /// The item's download, played or shared before any search.
  final OfflineLookup offline;
  final CachedLookup cached;
  final PeerLookup? peerLookup;
  final PlaybackDiscovery? discover;
  PeerFile? _peerFile;

  /// The paired device's copy that plays; null when it is this device's own.
  PeerFile? get peerFile => _peerFile;
  bool _pinnedSource = false;
  final PeerRecoveryPolicy peerRecoveryPolicy;
  final Duration peerStallGrace;

  /// Bounds a stop held up by a hung native open, e.g. an unreachable peer.
  final Duration stopTimeout;
  Object? _peerRecovery;
  PeerFile? _fallbackOrigin;
  Duration? _lastPosition, _peerSeekTarget;
  late final PeerStallWatchdog _peerWatchdog;
  late final StreamSubscription<Duration> _peerPositions;
  late final StreamSubscription<bool> _peerEnds;
  late final Timer _peerLinks;
  final PeerLoss _peerLoss;

  /// The device playback comes from is gone; its buffer still plays.
  bool _peerGone = false;

  /// What takes over from it, started ahead.
  PendingStream? _peerStandIn;
  bool _standInReady = false;

  /// Where the video was when its device was lost.
  Duration _lostAt = Duration.zero;
  Duration get resumePosition =>
      _lastPosition ?? _start ?? _player.state.position;

  /// The video ran out long before its end, as the device it came from was
  /// lost. Nothing was finished.
  bool get cutShort {
    final state = _player.state;
    return _peerFile != null &&
        state.completed &&
        state.duration - state.position > const Duration(seconds: 30);
  }

  void allowPeerRecovery() => _pinnedSource = false;
  Set<Uri> _failedPeers = {};

  /// Completes once the video output's render context exists. Torrent
  /// preparation runs alongside it; opening media waits for it.
  final Future<void> Function() outputReady;

  /// Whether media starts as it opens. Read when it is ready, since the
  /// viewer or focus can change it during preparation.
  bool Function() canAutoplay = () => true;

  final status = ValueNotifier<StreamStatus?>(null);
  PlaybackItem? _item;

  /// The item being streamed, set once the one before it has stopped.
  PlaybackItem? get item => _item;

  /// Where the current item was asked to start, kept for torrents that
  /// replace one that failed before playing.
  Duration? _start;
  DownloadAhead? _downloadAhead;
  TorrentStreamSession? _session;
  TorrentStream? _served;

  /// Peers are excluded: only this machine's verified torrent pieces or files.
  String? get previewSource {
    if (_served case final served?) return '${served.uri}/preview';
    final current = status.value;
    if (_local &&
        current?.stage == StreamStage.streaming &&
        current?.peer == null) {
      return current?.localFile;
    }
    return null;
  }

  TorrentCandidate? _candidate;
  StreamSubscription<TorrentStreamState>? _transfer;
  CancelToken? _cancel;
  final _cleanup = CleanupQueue();
  late final PlaybackErrors _errors;
  int? _openingGeneration;

  /// A downloaded file is open in the player instead of a session.
  bool _local = false;

  /// Holds a paired device's subtitles while its download plays.
  Directory? _peerSubtitles;
  Timer? _switchTimer;
  int _generation = 0, _autoSwitches = 0;
  int get generation => _generation;

  /// Streams [item] from [torrent], or the best of [options], or the best
  /// [find] returns, from [start] when given. [source] is tried first, and
  /// nothing else is while [pinSource] holds, until [allowPeerRecovery]. A
  /// [remembered] torrent gives way to a copy on this or a paired device.
  Future<void> play(
    PlaybackItem item, {
    TorrentCandidate? torrent,
    TorrentResolution? options,
    Duration? start,
    Set<Uri> failedPeers = const {},
    OfflineSource? source,
    bool pinSource = false,
    bool remembered = false,
  }) async {
    _peerRecovery = null;
    _peerWatchdog.reset();
    _lastPosition = start;
    _peerSeekTarget = null;
    _fallbackOrigin = null;
    _dropBackup();
    _dropStandIn();
    _peerGone = false;
    final generation = await _begin();
    if (generation == null) return;
    _item = item;
    _peerFile = null;
    _pinnedSource = pinSource && source is PeerFile;
    _failedPeers = {...failedPeers};
    _start = start;
    _autoSwitches = 0;
    // The torrent a cached source names may be parked here too, further along
    // than opening it again would be.
    final cached = source is CachedPlayback ? source : null;
    if ((source == null || cached != null) &&
        await _resume(
          generation,
          item,
          cached?.torrent ?? torrent,
          options,
          start,
          fileIndex: cached?.fileIndex,
        )) {
      // A newer play may already own the preparation; leave it be.
      if (!_stale(generation)) prepared?.clear();
      return;
    }
    if (_stale(generation)) return;
    await _playFrom(
      generation,
      item,
      torrent: torrent,
      options: options,
      start: start,
      source: source,
      remembered: remembered,
    );
  }

  /// Streams the current item from [candidate] instead, the viewer's
  /// choice; a video already playing resumes where it was. [options]
  /// replaces the torrents offered, after a search under another title.
  Future<void> switchTo(
    TorrentCandidate candidate, {
    TorrentResolution? options,
  }) => _switchByViewer(candidate, options);

  Future<void> close() => _close();
  Future<void> park() => _park();
  void switchNow() => _switchNow();
  void hold() => _hold();
  bool unplayable() => _unplayable();

  /// Engine-side swarm, piece and read-wait detail on the current torrent;
  /// null without one or when the engine cannot answer.
  Future<Map<String, Object?>?> diagnose() => _diagnose();

  Future<void> seek(Duration position) {
    _lastPosition = position;
    if (_peerFile != null) _peerSeekTarget = position;
    _peerWatchdog.reset();
    final generation = _generation;
    return _adapter.seek(
      _session,
      position,
      isCurrent: () => !_stale(generation),
    );
  }

  void dispose() {
    _peerRecovery = null;
    _peerWatchdog.dispose();
    unawaited(_peerPositions.cancel());
    unawaited(_peerEnds.cancel());
    _peerLinks.cancel();
    _dropStandIn();
    _generation++;
    _errors.dispose();
    _switchTimer?.cancel();
    _dropBackup();
    audio.dispose();
    subtitles.dispose();
    status.dispose();
  }

  void _update(int generation, StreamStatus Function(StreamStatus s) change) {
    if (!_stale(generation)) status.value = change(status.value!);
  }

  bool _stale(int generation) => generation != _generation;
}
