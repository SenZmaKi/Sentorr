import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../app/services.dart';
import '../collections/providers.dart';
import '../imdb/providers.dart';
import '../library/playback.dart';
import '../torrents/resolution_models.dart';
import 'models.dart';
import 'stream/offline_source.dart';
import 'recovery.dart';
import 'preparation.dart';
import 'queue_builder.dart';

final _log = Logger('sentorr.player');

/// An open player: what was asked for and the queue built from it.
class PlayerSession {
  const PlayerSession({
    required this.request,
    this.queue,
    this.error,
    this.resolving = false,
    this.autoplay = true,
    this.starts = const {},
    this.torrents = const {},
    this.options = const {},
    this.source,
    this.sourceItem,
    this.pinSource = false,
    this.rememberedItem,
  });

  final PlayRequest request;

  /// The copy chosen for [sourceItem], played on its first open only.
  final OfflineSource? source;
  final String? sourceItem;

  /// The chosen copy when [itemId] is the item it was chosen for.
  OfflineSource? sourceFor(String itemId) =>
      itemId == sourceItem ? source : null;

  /// [source] alone may play, with no reconnect or fallback, until a handoff
  /// is accepted.
  final bool pinSource;

  /// The item whose torrent is only what it last streamed from: a download
  /// or a paired copy made since plays first. Null when the viewer chose it.
  final String? rememberedItem;

  /// Whether the session starts out wanting to play. Recovery and a handoff
  /// prepare media paused until told to play; see [PlaybackIntent].
  final bool autoplay;
  final Map<String, Duration> starts;

  /// Null until the first item is known, e.g. a series' first episode.
  final PlayQueue? queue;

  /// The queue could not be built; [queue] keeps whatever already plays.
  final Object? error;

  /// The rest of the queue (or the next season) is being fetched.
  final bool resolving;

  /// The torrent the viewer chose for an item, by item ID. Items without
  /// one stream the best torrent found when they start.
  final Map<String, TorrentCandidate> torrents;

  /// Everything found alongside a chosen torrent, by item ID, so the
  /// player can fall back through it and offer it to switch to.
  final Map<String, TorrentResolution> options;

  PlaybackItem? get current => queue?.current;

  PlayerSession copyWith({
    PlayQueue? queue,
    Object? error,
    bool? resolving,
    Map<String, TorrentCandidate>? torrents,
    Map<String, TorrentResolution>? options,
  }) => PlayerSession(
    request: request,
    source: source,
    sourceItem: sourceItem,
    pinSource: pinSource,
    rememberedItem: rememberedItem,
    autoplay: autoplay,
    starts: starts,
    queue: queue ?? this.queue,
    error: error,
    resolving: resolving ?? this.resolving,
    torrents: torrents ?? this.torrents,
    options: options ?? this.options,
  );
}

final queueBuilderProvider = Provider<QueueBuilder>(
  (ref) => QueueBuilder(
    ref.watch(imdbRepositoryProvider),
    (id) => ref.read(titleDetailsProvider(id).future),
    collection: (id) => ref.read(movieCollectionProvider(id).future),
  ),
);

/// The open player session; null while the player is closed.
final playerSessionProvider =
    NotifierProvider<PlayerSessionNotifier, PlayerSession?>(
      PlayerSessionNotifier.new,
    );

class PlayerSessionNotifier extends Notifier<PlayerSession?> {
  CancelToken? _cancel, _extending;
  String? _advanceFrom;

  QueueBuilder get _builder => ref.read(queueBuilderProvider);

  /// The open session and its queue, for callers outside the notifier.
  PlayerSession? get session => state;
  PlayQueue? get queue => state?.queue;

  @override
  PlayerSession? build() {
    ref.onDispose(() => _cancel?.cancel());
    return null;
  }

  /// Opens the player on [request]; the first item plays as soon as it is
  /// known and the rest of the queue fills in behind it. A [queue] already
  /// built for the request is used as is. [torrent] is the release chosen
  /// for the first item, from [options], or just [remembered] from last
  /// time. [pinSource] holds playback to [source] alone.
  void play(
    PlayRequest request, {
    PlayQueue? queue,
    TorrentCandidate? torrent,
    TorrentResolution? options,
    Duration? start,
    bool autoplay = true,
    OfflineSource? source,
    bool pinSource = false,
    bool remembered = false,
  }) {
    final cancel = _restart();
    final first = queue ?? _builder.immediate(request);
    _log.info(
      'Opening player on ${first?.current ?? request.subject.title}'
      '${torrent == null ? '' : ' with ${torrent.release.name}'}',
    );
    state = PlayerSession(
      request: request,
      source: first == null ? null : source,
      sourceItem: source == null ? null : first?.current.id,
      pinSource: pinSource,
      rememberedItem: remembered && torrent != null ? first?.current.id : null,
      autoplay: autoplay,
      starts: {if (first != null && start != null) first.current.id: start},
      queue: first,
      resolving: queue == null,
      torrents: {
        if (first != null && torrent != null) first.current.id: torrent,
      },
      options: {
        if (first != null && options != null) first.current.id: options,
      },
    );
    if (queue == null) _resolve(request, cancel);
  }

  /// Remembers the viewer's torrent for [itemId], so returning to the item
  /// streams it again.
  void chooseTorrent(
    String itemId,
    TorrentCandidate torrent, {
    TorrentResolution? options,
  }) {
    final s = state;
    if (s == null) return;
    state = s.copyWith(
      resolving: s.resolving,
      error: s.error,
      torrents: {...s.torrents, itemId: torrent},
      options: options == null ? null : {...s.options, itemId: options},
    );
  }

  void retry() {
    final s = state;
    if (s != null && s.queue == null) play(s.request);
  }

  /// Retry queue metadata without restarting the item already playing.
  void retryNext() {
    final s = state;
    if (s == null || s.resolving) return;
    final queue = s.queue;
    if (queue != null && queue.canExtend) {
      _extend(queue, thenAdvance: false);
    } else {
      final cancel = _restart();
      state = s.copyWith(resolving: true);
      _resolve(s.request, cancel);
    }
  }

  /// Moves to the next item, or once it is known when it is still being
  /// fetched; [cancelAdvance] calls that off.
  void next() {
    final queue = state?.queue;
    if (queue == null) return;
    if (queue.next != null) {
      jump(queue.index + 1);
    } else if (queue.canExtend) {
      _extend(queue, thenAdvance: true);
    } else if (state!.resolving) {
      _advanceFrom = queue.current.id;
    }
  }

  /// Stays on the current item when a pending next one arrives.
  void cancelAdvance() => _advanceFrom = null;

  void previous() {
    final queue = state?.queue;
    if (queue?.previous != null) jump(queue!.index - 1);
  }

  void jump(int index) {
    _advanceFrom = null;
    final s = state, queue = s?.queue;
    if (s == null || queue == null || index == queue.index) return;
    final moved = queue.at(index);
    _log.info(
      'Queue moved to ${moved.current} (${index + 1}/${queue.items.length})',
    );
    state = s.copyWith(queue: moved, resolving: s.resolving);
    // Fetch what follows while the last loaded episode plays.
    if (moved.next == null && moved.canExtend && !s.resolving) {
      _extend(moved, thenAdvance: false);
    }
  }

  void close() {
    ref.read(playbackRecoveryProvider).save(null).ignore();
    ref.read(preparedStreamsProvider).clear();
    if (state != null) _log.info('Closing player');
    _restart();
    state = null;
  }

  CancelToken _restart() {
    _cancel?.cancel();
    _extending = null;
    _advanceFrom = null;
    return _cancel = CancelToken();
  }

  Future<void> _resolve(PlayRequest request, CancelToken cancel) async {
    try {
      final queue = await _resolveOrDownloaded(request, cancel);
      if (!ref.mounted) return;
      final s = state;
      if (cancel != _cancel || s == null) return;
      // Keep the item already playing current, wherever it sits now.
      final playing = s.current?.id;
      final at = playing == null
          ? queue.index
          : queue.items.indexWhere((i) => i.id == playing);
      _log.info('Queue ready: ${queue.items.length} ${queue.kind.name}');
      state = s.copyWith(
        queue: queue.at(at < 0 ? queue.index : at),
        resolving: false,
      );
      final resolved = state?.queue;
      if (resolved == null) return;
      final advance = _advanceFrom == resolved.current.id;
      if (resolved.next == null && resolved.canExtend) {
        _extend(resolved, thenAdvance: advance);
      } else {
        _advanceFrom = null;
        if (advance && resolved.next != null) jump(resolved.index + 1);
      }
    } catch (error, stack) {
      if (!ref.mounted || cancel != _cancel || _cancelled(error)) return;
      _log.warning('Could not build play queue', error, stack);
      _advanceFrom = null;
      state = state?.copyWith(error: error, resolving: false);
    }
  }

  Future<void> _extend(PlayQueue queue, {required bool thenAdvance}) async {
    final cancel = _cancel;
    if (cancel == null) return;
    if (thenAdvance) _advanceFrom = queue.current.id;
    if (_extending == cancel) return;
    _extending = cancel;
    state = state?.copyWith(resolving: true);
    try {
      final extended = await _extendOrDownloaded(queue, cancel);
      if (!ref.mounted) return;
      final s = state;
      if (cancel != _cancel || s?.queue == null) return;
      final playing = s!.queue!.current.id;
      final current = extended.items.indexWhere((item) => item.id == playing);
      final next = extended.at(current < 0 ? s.queue!.index : current);
      final advance = _advanceFrom == playing;
      _advanceFrom = null;
      _extending = null;
      _log.info(
        'Queue extended by ${extended.items.length - queue.items.length} items',
      );
      state = s.copyWith(queue: next, resolving: false);
      if (advance && next.next != null) jump(next.index + 1);
    } catch (error, stack) {
      if (!ref.mounted || cancel != _cancel || _cancelled(error)) return;
      _log.warning('Could not load the next episodes', error, stack);
      state = state?.copyWith(error: error, resolving: false);
    } finally {
      if (_extending == cancel) {
        _extending = null;
        _advanceFrom = null;
      }
    }
  }

  /// The queue for [request], or what is downloaded of its series or
  /// collection when that cannot be fetched, e.g. offline.
  Future<PlayQueue> _resolveOrDownloaded(
    PlayRequest request,
    CancelToken cancel,
  ) async {
    try {
      return await _builder.resolve(request, cancel);
    } catch (error) {
      final downloaded = _cancelled(error)
          ? null
          : downloadedQueue(ref, request);
      if (downloaded == null) rethrow;
      _log.info('Queueing downloads instead', error);
      return downloaded;
    }
  }

  /// [queue] with what follows it, or with the series' later downloads
  /// when that cannot be fetched.
  Future<PlayQueue> _extendOrDownloaded(
    PlayQueue queue,
    CancelToken cancel,
  ) async {
    try {
      return await _builder.extend(queue, cancel);
    } catch (error) {
      final downloaded = _cancelled(error)
          ? null
          : withDownloadedAfter(ref, queue);
      if (downloaded == null) rethrow;
      _log.info('Queueing later downloaded episodes instead', error);
      return downloaded;
    }
  }

  bool _cancelled(Object error) =>
      error is DioException && CancelToken.isCancel(error);
}
