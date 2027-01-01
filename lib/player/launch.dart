import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../library/planner.dart';
import '../library/playback.dart';
import '../media/finder.dart';
import '../settings/notifier.dart';
import '../shared/errors/error_reports.dart';
import '../torrents/match.dart';
import '../torrents/models.dart';
import '../torrents/providers.dart';
import '../torrents/resolution_models.dart';
import '../watching/notifier.dart';
import 'models.dart';
import 'prefetch.dart';
import 'preparation.dart';
import 'queue_builder.dart';
import 'session.dart';
import 'stream/offline_source.dart';
import 'torrent_lookup.dart';

final _log = Logger('sentorr.launch');

/// Finding a torrent for what the viewer asked to play, before the player
/// opens. Searching until [resolution] or [error] arrives.
class PlaybackLaunch {
  const PlaybackLaunch({
    required this.request,
    required this.preferences,
    this.item,
    this.query,
    this.resolution,
    this.match,
    this.error,
    this.peer,
    this.peerBuffered = false,
    this.early,
  });

  final PlayRequest request;
  final TorrentPreferences preferences;

  /// What will play; null until known, e.g. a series' first episode.
  final PlaybackItem? item;

  /// The search as last run, including any title the viewer typed.
  final TorrentQuery? query;
  final TorrentResolution? resolution;

  /// The best candidate judged against [preferences]; null on a miss.
  final TorrentMatch? match;

  /// The item or search could not be prepared at all.
  final Object? error;

  /// The paired device that has [item], offered before any search.
  final String? peer;
  final bool peerBuffered;

  /// Set when [request] is not out yet and the viewer asked to look anyway:
  /// what to warn them of. Nothing then starts until they choose it.
  final String? early;

  bool get searching => resolution == null && error == null && peer == null;
}

/// The launch in progress; null when nothing is being prepared.
final playbackLaunchProvider =
    NotifierProvider<PlaybackLaunchNotifier, PlaybackLaunch?>(
      PlaybackLaunchNotifier.new,
    );

/// Something to settle with the viewer before playback starts, e.g. a one-time
/// offer. The interface sets it; playback waits for it to finish.
typedef BeforePlayback = Future<void> Function();

class PlaybackLaunchNotifier extends Notifier<PlaybackLaunch?> {
  CancelToken? _cancel;

  BeforePlayback? beforePlayback;
  (PlayRequest, {String? early})? _waiting;
  final _starts = Expando<Duration>();

  /// The whole queue, when building it was needed to find the first item.
  PlayQueue? _prepared;
  LaunchPrefetchEntry? _prefetched;

  /// The paired device's copy the launch offers, verified; played as is.
  PeerFile? _peer;

  @override
  PlaybackLaunch? build() {
    ref.onDispose(() {
      _cancel?.cancel();
      _prefetched?.cancel.cancel();
    });
    return null;
  }

  /// Finds a torrent for [request]. An exact match plays at once when the
  /// viewer has turned review off; anything else waits for [play].
  /// [early] warns about a title not out yet; see [PlaybackLaunch.early].
  /// [at] is where to begin instead of where this device left off.
  void start(PlayRequest request, {String? early, Duration? at}) {
    _starts[request] = at;
    final before = beforePlayback;
    if (before == null) return _start(request, early: early);
    final asked = _waiting != null;
    _waiting = (request, early: early);
    if (asked) return;
    before()
        .catchError((Object error, StackTrace stack) {
          _log.warning('Could not prepare for playback', error, stack);
        })
        .whenComplete(() {
          final next = _waiting;
          _waiting = null;
          if (ref.mounted && next != null) _start(next.$1, early: next.early);
        });
  }

  void _start(PlayRequest request, {String? early}) {
    _log.info('Launching ${request.subject.title} (${request.subject.id})');
    final cancel = _restart();
    _prepared = null;
    _prefetched = ref.read(launchPrefetchProvider).take(request);
    state = PlaybackLaunch(
      request: request,
      preferences: torrentPreferencesFor(ref.read(settingsProvider).torrents),
      early: early,
    );
    _run(cancel, reuseSaved: early == null);
  }

  /// Searches again, optionally under another [title].
  void retry({String? title}) {
    final s = state;
    if (s == null) return;
    if (s.item == null) return start(s.request, early: s.early);
    final cancel = _restart();
    state = PlaybackLaunch(
      request: s.request,
      preferences: s.preferences,
      item: s.item,
      query: s.query,
      early: s.early,
    );
    final name = title?.trim();
    _log.info(
      'Retrying search for ${s.item}${name == null ? '' : ' as "$name"'}',
    );
    _run(
      cancel,
      title: name == null || name.isEmpty ? null : name,
      skipPeer: true,
    );
  }

  /// Opens the player on the paired device's copy the launch offers.
  void playFromPeer() {
    final s = state;
    if (s == null || s.peer == null) return;
    final queue = _prepared;
    final source = _peer;
    _log.info('Playing ${s.item} from ${s.peer}');
    cancel();
    ref
        .read(playerSessionProvider.notifier)
        .play(
          s.request,
          queue: queue,
          source: source,
          start: _starts[s.request],
        );
  }

  /// Passes on the paired device's copy and finds a torrent instead.
  void streamInstead() {
    final s = state;
    if (s == null || s.peer == null) return;
    final cancel = _restart();
    state = PlaybackLaunch(
      request: s.request,
      preferences: s.preferences,
      item: s.item,
      early: s.early,
    );
    _run(cancel, reuseSaved: s.early == null, skipPeer: true);
  }

  /// Opens the player on the launch's item with [torrent].
  void play(TorrentCandidate torrent) {
    final s = state;
    if (s == null || s.item == null) return;
    final queue = _prepared;
    _log.info('Playing ${s.item} from ${torrent.release.name}');
    _restart(keepPreparation: true);
    _prepared = null;
    state = null;
    ref
        .read(playerSessionProvider.notifier)
        .play(
          s.request,
          queue: queue,
          torrent: torrent,
          options: s.resolution,
          start: _starts[s.request],
        );
  }

  /// Downloads the launch's item with [torrent] instead of playing it.
  void download(TorrentCandidate torrent) {
    final item = state?.item;
    if (item == null) return;
    cancel();
    unawaited(
      ref
          .read(downloadPlannerProvider)
          .download(item, torrent: torrent)
          .then<void>(
            (_) {},
            onError: (Object error, StackTrace stack) => ErrorReports.report(
              "Couldn't download ${item.label}",
              error,
              stack,
            ),
          ),
    );
  }

  void cancel() {
    _restart();
    _prepared = null;
    state = null;
  }

  CancelToken _restart({bool keepPreparation = false}) {
    _peer = null;
    if (!keepPreparation) ref.read(preparedStreamsProvider).clear();
    _prefetched?.cancel.cancel();
    _prefetched = null;
    _cancel?.cancel();
    return _cancel = CancelToken();
  }

  Future<void> _run(
    CancelToken cancel, {
    String? title,
    bool reuseSaved = false,
    bool skipPeer = false,
  }) async {
    try {
      final entry = _prefetched;
      final known = state!.item;
      final (item, queue) = known != null
          ? (known, null)
          : await _item(state!.request, cancel);
      if (cancel != _cancel || !ref.mounted) return;
      // Only this launch's own queue: a cancelled one must not leak into it.
      if (queue != null) _prepared = queue;
      final languages = ref.read(settingsProvider).torrents.languages;
      final query = torrentQueryFor(
        item,
        languages: languages,
        title: title ?? state!.query?.title,
      );
      final preferences = state!.preferences;
      final saved = reuseSaved
          ? ref.read(watchHistoryProvider.notifier).savedRelease(item.id)
          : null;
      final lookup = ref
          .read(mediaFinderProvider)
          .playback(
            item,
            cancel: cancel,
            peers: !skipPeer,
            search: (token) async {
              if (saved != null) {
                return TorrentResolution(
                  query: query,
                  candidates: [
                    TorrentCandidate(
                      release: saved,
                      score: 0,
                      qualityScore: 0,
                      availabilityScore: 0,
                      sizeScore: 0,
                      requiresFileSelection: saved.isPack,
                    ),
                  ],
                  failures: const [],
                );
              }
              if (entry != null) {
                var waiting = true;
                token.whenCancel.then((error) {
                  if (waiting) entry.cancel.cancel(error);
                });
                try {
                  final prefetched = await entry.result;
                  if (cancel == _cancel) _prepared ??= prefetched.queue;
                  if (prefetched.resolution != null) {
                    return prefetched.resolution!;
                  }
                } on Object catch (error) {
                  if (cancel != _cancel) rethrow;
                  _log.info('Page search failed, searching again: $error');
                } finally {
                  waiting = false;
                }
              }
              return ref
                  .read(torrentResolverProvider)
                  .resolve(query, preferences: preferences, cancelToken: token);
            },
          );
      final offline =
          await lookup.local ??
          await lookup.peer ??
          // Having asked to stream, the viewer is past being asked again.
          (skipPeer ? null : missingDownloadFor(ref, item));
      if (cancel != _cancel || !ref.mounted) {
        lookup.close();
        return;
      }
      if (offline != null) lookup.close();
      if (offline is PeerFile) {
        if (!skipPeer) {
          // Another device's copy: the viewer gets a moment to stream instead.
          _log.info('Offering $item from ${offline.deviceName}');
          _peer = offline;
          state = PlaybackLaunch(
            request: state!.request,
            preferences: state!.preferences,
            item: item,
            peer: offline.deviceName,
            peerBuffered: offline.buffered,
            early: state!.early,
          );
          return;
        }
      } else if (offline != null) {
        // Downloaded or downloading: the player uses that, no search. It
        // also explains a finished file that has gone missing.
        _log.info(
          offline is MissingFile
              ? 'The download of $item is missing at ${offline.path}'
              : 'Playing $item from its download',
        );
        final queue = _prepared;
        final request = state!.request;
        this.cancel();
        ref
            .read(playerSessionProvider.notifier)
            .play(request, queue: queue, start: _starts[request]);
        return;
      }
      if (offline == null && !skipPeer) {
        _log.info('No paired device can play $item; streaming instead');
      }
      if (saved != null) {
        // Resuming: the torrent last streamed for it, no search.
        _log.info('Resuming $item from ${saved.name}');
        final queue = _prepared;
        final request = state!.request;
        this.cancel();
        ref
            .read(playerSessionProvider.notifier)
            .play(
              request,
              queue: queue,
              start: _starts[request],
              torrent: TorrentCandidate(
                release: saved,
                score: 0,
                qualityScore: 0,
                availabilityScore: 0,
                sizeScore: 0,
                requiresFileSelection: saved.isPack,
              ),
            );
        return;
      }
      state = PlaybackLaunch(
        request: state!.request,
        preferences: preferences,
        item: item,
        query: query,
        early: state!.early,
      );
      final resolution = await lookup.torrents;
      lookup.close();
      if (cancel != _cancel) return;
      final match = TorrentMatch.of(resolution, preferences);
      _log.info(
        match == null
            ? 'No torrent found for $item'
            : '${match.exact ? 'Exact' : 'Close'} match for $item: '
                  '${match.candidate.release.name}'
                  '${match.concerns.isEmpty ? '' : ' (${match.concerns.map((c) => c.name).join(', ')})'}',
      );
      state = PlaybackLaunch(
        request: state!.request,
        preferences: preferences,
        item: item,
        query: query,
        resolution: resolution,
        match: match,
        early: state!.early,
      );
      if (state!.early != null) return;
      if (match != null && match.exact) {
        ref.read(preparedStreamsProvider).start(item, match.candidate);
      }
      final review = ref.read(settingsProvider).torrents.reviewExactMatches;
      if (match != null && match.exact && !review) play(match.candidate);
    } catch (error, stack) {
      if (cancel != _cancel || _cancelled(error)) return;
      _log.warning('Could not find a torrent for ${state?.item}', error, stack);
      final s = state!;
      state = PlaybackLaunch(
        request: s.request,
        preferences: s.preferences,
        item: s.item,
        query: s.query,
        error: error,
        early: s.early,
      );
    }
  }

  /// The item [request] starts on, with its queue when building one was
  /// needed to find it.
  Future<(PlaybackItem, PlayQueue?)> _item(
    PlayRequest request,
    CancelToken cancel,
  ) async {
    final builder = ref.read(queueBuilderProvider);
    final immediate = builder.immediate(request);
    if (immediate != null) return (immediate.current, null);
    PlayQueue queue;
    try {
      queue = await builder.resolve(request, cancel);
    } catch (error) {
      // Offline, a series can still start on what is downloaded.
      final downloaded = _cancelled(error) || cancel != _cancel || !ref.mounted
          ? null
          : downloadedQueue(ref, request);
      if (downloaded == null) rethrow;
      _log.info('Starting on downloaded episodes instead: $error');
      queue = downloaded;
    }
    return (queue.current, queue);
  }

  bool _cancelled(Object error) =>
      error is DioException && CancelToken.isCancel(error);
}
