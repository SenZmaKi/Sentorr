import 'dart:async';
import 'dart:isolate';
import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:logging/logging.dart';

import '../player/models.dart';
import '../settings/skip_settings.dart';
import 'detect/chapters.dart';
import 'detect/chromaprint.dart';
import 'detect/ffmpeg_audio.dart';
import 'detect/frames.dart';
import 'detect/season_match.dart';
import 'detection.dart';
import 'models.dart';
import 'resolve.dart';
import 'screenshots.dart';
import 'store.dart';

final _log = Logger('sentorr.skip');

/// A community database's timestamps for the playing item.
typedef _Lookup = Future<EpisodeSegments> Function(CancelToken cancel);

/// Detection for one playing item; replaced when the item changes.
class ItemRun {
  ItemRun(this.owner, this.item);

  final SkipDetection owner;
  final PlaybackItem item;
  final _found = <SkipSource, EpisodeSegments>{};
  final _cancel = CancelToken();
  final _grey = GreyRun();
  StreamSubscription<Duration>? _ticks;
  FrameSampler? _sampler;
  bool _closed = false, _headBusy = false, _tailBusy = false;
  bool _headDone = false, _tailDone = false, _audioFailed = false;
  bool _chaptersRead = false;
  final _communityStarted = <SkipSource>{};
  int _lastSecond = -1, _framesSeen = 0;
  Duration? _nextFrame, _lastFrame;

  /// Readable progress per source, shown in Stats for Nerds.
  final status = <String, String>{};

  String? _season;
  Map<int, EpisodeRecord> _others = {};
  EpisodeRecord _own = const EpisodeRecord();
  bool _mediaInitialized = false;
  String? _mediaKey;

  bool get _currentMedia =>
      !_closed &&
      owner.playback.readyFor(item) &&
      owner.playback.mediaKey == _mediaKey;

  bool get ready => _mediaInitialized && _currentMedia;

  static const _frameStep = Duration(seconds: 5);

  Future<void> start() async {
    final season = item.season, episode = item.episode;
    if (item.isEpisode && season != null && episode != null) {
      _season = '${item.series!.id}/$season';
      _others = await owner.store.season(_season!);
      _own = _others.remove(episode) ?? const EpisodeRecord();
      status['Season cache'] =
          '${_others.length} other episodes'
          '${_own.head == null ? '' : ', this one fingerprinted'}';
    }
    if (_closed) return;
    final settings = owner.settings();
    status['Season cache'] ??= 'not an episode';
    for (final (source, label) in [
      (SkipSource.chapters, 'File chapters'),
      (SkipSource.audio, 'Opening audio'),
      (SkipSource.audio, 'Ending audio'),
      (SkipSource.video, 'Credits frames'),
      (SkipSource.introDb, 'IntroDB'),
      if (owner.theIntroDb != null) (SkipSource.theIntroDb, 'TheIntroDB'),
    ]) {
      status[label] = !settings.enabled(source)
          ? 'off'
          : source == SkipSource.audio && _season == null
          ? 'episodes only'
          : 'waiting';
    }
    settingsChanged();
    _ticks = owner.playback.positions.listen(_tick);
    publish();
  }

  void settingsChanged() {
    if (_closed) return;
    final theIntroDb = owner.theIntroDb;
    for (final (source, label, lookup) in <(SkipSource, String, _Lookup)>[
      // IntroDB numbers episodes as IMDb does, so it takes the series.
      (
        SkipSource.introDb,
        'IntroDB',
        (cancel) => owner.introDb.segments(
          item.isEpisode ? item.series!.id : item.id,
          season: item.isEpisode ? item.season : null,
          episode: item.isEpisode ? item.episode : null,
          cancelToken: cancel,
        ),
      ),
      if (theIntroDb != null)
        (
          SkipSource.theIntroDb,
          'TheIntroDB',
          (cancel) => theIntroDb.segments(
            item.id,
            episode: item.isEpisode,
            cancelToken: cancel,
          ),
        ),
    ]) {
      if (owner.settings().enabled(source) && _communityStarted.add(source)) {
        status[label] = 'looking up';
        unawaited(_community(source, label, lookup));
      }
    }
    publish();
  }

  void publish() {
    if (_closed) return;
    owner.segments.value = resolveSegments(_found, owner.settings().sources);
  }

  void _put(Segment segment) {
    _found[segment.source] = (_found[segment.source] ?? const EpisodeSegments())
        .withSegment(segment);
  }

  void _add(Segment segment) {
    if (_closed) return;
    _log.fine('Found ${segment.kind.name} of $item: $segment');
    _put(segment);
    publish();
    if (segment.source != SkipSource.introDb &&
        segment.source != SkipSource.theIntroDb) {
      _own = _own.copyWith(segments: {..._own.segments, segment.kind: segment});
      _save();
    }
  }

  /// Timestamps a community database has for this item.
  Future<void> _community(
    SkipSource source,
    String label,
    _Lookup lookup,
  ) async {
    try {
      final found = await lookup(_cancel);
      if (_closed) return;
      status[label] = found.isEmpty
          ? 'nothing for this item'
          : describeSegments(found);
      if (found.isEmpty) return;
      _found[source] = found;
      _log.fine('$label has ${found.byKind.keys.map((k) => k.name)} for $item');
      publish();
    } on DioException catch (_) {
      // Cancelled with this item.
    }
  }

  void _tick(Duration position) {
    if (_closed || !owner.playback.readyFor(item)) return;
    final mediaKey = owner.playback.mediaKey;
    if (_mediaInitialized && mediaKey != _mediaKey) {
      // The viewer chose another torrent for the same episode. Its chapters,
      // fingerprints and measured timestamps must be read again.
      owner.follow(item, force: true);
      return;
    }
    if (!_mediaInitialized) {
      _mediaInitialized = true;
      _mediaKey = mediaKey;
      if (mediaKey == null || _own.mediaKey != mediaKey) {
        _own = EpisodeRecord(mediaKey: mediaKey);
      } else {
        for (final segment in _own.segments.values) {
          _put(segment);
        }
        publish();
      }
    }
    if (position.inSeconds == _lastSecond) {
      return;
    }
    _lastSecond = position.inSeconds;
    final duration = owner.playback.duration;
    if (duration <= Duration.zero) return;
    final settings = owner.settings();
    if (settings.enabled(SkipSource.audio) &&
        _season != null &&
        !_audioFailed) {
      _audioWindows(duration);
    }
    if (settings.enabled(SkipSource.video)) _frames(position, duration);
    if (settings.enabled(SkipSource.chapters) && !_chaptersRead) {
      _chaptersRead = true;
      unawaited(_chapters(duration));
    }
  }

  /// Named chapters of the file itself, read once its duration is known.
  Future<void> _chapters(Duration duration) async {
    try {
      final chapters = await owner.playback.chapters();
      if (!_currentMedia) return;
      final found = segmentsFromChapters(chapters, duration);
      status['File chapters'] = chapters.isEmpty
          ? 'none in this file'
          : found.isEmpty
          ? '${chapters.length} chapters, none named intro or credits'
          : describeSegments(found);
      if (found.isEmpty) return;
      _found[SkipSource.chapters] = found;
      publish();
    } on Exception catch (error) {
      status['File chapters'] = 'unavailable: $error';
      _log.info('Could not read chapters of $item: $error');
    }
  }

  /// Fingerprints the opening and the ending once their bytes are here, and
  /// compares them with the season's other episodes.
  void _audioWindows(Duration duration) {
    final length = duration.inMilliseconds / 1000;
    // A third, at most 10 minutes: some cold opens run past 8 minutes.
    final head = math.min(600.0, length / 3);
    final tail = math.min(480.0, length / 4);
    if (!_headDone && !_headBusy && status['Opening audio'] == 'waiting') {
      status['Opening audio'] =
          'waiting for the first ${clockLabel(head)} to download';
    }
    if (!_tailDone && !_tailBusy && status['Ending audio'] == 'waiting') {
      status['Ending audio'] =
          'waiting for the last ${clockLabel(tail)} to download';
    }
    if (!_headDone && !_headBusy && owner.playback.downloaded(0, head)) {
      _headBusy = true;
      unawaited(_window(0, head, opening: true));
    }
    if (!_tailDone &&
        !_tailBusy &&
        owner.playback.downloaded(length - tail, length)) {
      _tailBusy = true;
      unawaited(_window(length - tail, tail, opening: false));
    }
  }

  Future<void> _window(
    double start,
    double seconds, {
    required bool opening,
  }) async {
    final label = opening ? 'Opening audio' : 'Ending audio';
    final watch = Stopwatch()..start();
    try {
      var window = opening ? _own.head : _own.tail;
      status[label] = window == null ? 'decoding' : 'matching (cached)';
      if (window == null) {
        final source = _decodable(owner.playback.source);
        if (source == null) return;
        final pcm = await owner.decode(source, start, seconds);
        if (!_currentMedia) return;
        final points = await Isolate.run(() => fingerprint(pcm));
        if (!_currentMedia) return;
        window = PrintWindow(points, start);
        _own = opening
            ? _own.copyWith(head: window)
            : _own.copyWith(tail: window);
        _save();
      }
      final others = [
        for (final record in _others.values)
          ?(opening ? record.head : record.tail),
      ];
      final current = window;
      final shared = await Isolate.run(
        () => sharedWithSeason(
          current,
          others,
          minSeconds: opening ? 15 : 30,
          maxSeconds: opening ? 150 : double.infinity,
        ),
      );
      if (!_currentMedia) return;
      status[label] = shared == null
          ? others.isEmpty
                ? 'fingerprinted; no other episode to compare yet'
                : 'no match in ${others.length} episodes'
          : '${opening ? 'intro' : 'credits'} '
                '${clockLabel(shared.aStart)}–${clockLabel(shared.aEnd)} '
                '(${others.length} episodes compared)';
      status[label] = '${status[label]} · ${watch.elapsedMilliseconds} ms';
      if (shared != null) {
        _add(
          Segment(
            opening ? SegmentKind.intro : SegmentKind.credits,
            _ms(shared.aStart),
            _ms(shared.aEnd),
            SkipSource.audio,
          ),
        );
      }
      if (opening) {
        _headDone = true;
      } else {
        _tailDone = true;
      }
    } on FfmpegException catch (error) {
      _audioFailed = true;
      status[label] = 'failed: ${error.message}';
      _log.info('Audio detection unavailable for $item: ${error.message}');
    } finally {
      if (opening) {
        _headBusy = false;
      } else {
        _tailBusy = false;
      }
    }
  }

  /// Samples the playing video near the end for a run of colourless frames.
  void _frames(Duration position, Duration duration) {
    if (_found[SkipSource.video]?[SegmentKind.credits] != null) return;
    final window = Duration(minutes: item.isEpisode ? 8 : 12);
    if (position < duration - window) {
      status['Credits frames'] =
          'starts at ${clockLabel((duration - window).inMilliseconds / 1000)}';
      return;
    }
    final sampler = _sampler ??= owner.playback.sampler();
    if (sampler == null || !sampler.available) {
      status['Credits frames'] = 'unavailable for this player';
      return;
    }
    if (_lastFrame != null && position < _lastFrame! - _frameStep * 2) {
      // Seeked back: earlier frames no longer lead up to this one.
      _grey.reset();
      _nextFrame = null;
    }
    for (final (at, stats) in sampler.poll()) {
      _grey.add(at, stats);
      _lastFrame = at;
      _framesSeen++;
      status['Credits frames'] =
          'sampling every 5 s · $_framesSeen frames · last '
          '${(stats.grey * 100).round()}% grey';
    }
    if (_grey.start case final start?) {
      status['Credits frames'] =
          'credits from ${clockLabel(start.inMilliseconds / 1000)} '
          '($_framesSeen frames)';
      _add(Segment(SegmentKind.credits, start, null, SkipSource.video));
      return;
    }
    if (_nextFrame == null || position >= _nextFrame!) {
      sampler.request(position);
      _nextFrame = position + _frameStep;
    }
  }

  void _save() {
    final season = _season, episode = item.episode;
    if (season == null || episode == null) return;
    unawaited(
      owner.store.save(season, episode, _own).catchError((Object error) {
        _log.info('Could not save skip data for $item: $error');
      }),
    );
  }

  void close() {
    _closed = true;
    _cancel.cancel();
    unawaited(_ticks?.cancel());
    _sampler?.dispose();
  }
}

Duration _ms(double seconds) =>
    Duration(milliseconds: (seconds * 1000).round());

/// FFmpeg reads plain paths more reliably than file: URIs.
String? _decodable(String? source) {
  if (source == null) return null;
  final uri = Uri.tryParse(source);
  return uri?.scheme == 'file' ? uri!.toFilePath() : source;
}

String clockLabel(double seconds) {
  final s = seconds.round();
  final h = s ~/ 3600, m = (s % 3600) ~/ 60, rest = s % 60;
  final mm = h > 0 ? m.toString().padLeft(2, '0') : '$m';
  return '${h > 0 ? '$h:' : ''}$mm:${rest.toString().padLeft(2, '0')}';
}

String describeSegments(EpisodeSegments segments) => segments.isEmpty
    ? 'nothing yet'
    : [
        for (final s in segments.byKind.values)
          '${s.kind.name} ${clockLabel(s.start.inMilliseconds / 1000)}'
              '${s.end == null ? '' : '–${clockLabel(s.end!.inMilliseconds / 1000)}'}'
              ' (${s.source.name})',
      ].join(' · ');
