import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:logging/logging.dart';

import 'extractor.dart';
import 'frame.dart';

final _log = Logger('sentorr.player.preview');

/// Serial, latest-request-wins extraction with a byte-bounded session cache.
class PreviewController extends ValueNotifier<PreviewFrame?> {
  PreviewController({
    required this.source,
    required this.allowed,
    FrameExtractor? extractor,
    this.onDiagnostic,
    this.available,
    this.bucket = const Duration(seconds: 5),
  }) : _extractor = extractor ?? PreviewExtractor(),
       super(null);
  final String? Function() source;
  final bool Function() allowed;
  final FutureOr<bool?> Function(Duration)? available;
  final FrameExtractor _extractor;
  final Duration bucket;
  final void Function(Map<String, Object?>)? onDiagnostic;
  final _requested = Stopwatch();
  bool get busy => _busy;

  /// The image shown is of somewhere else than what was asked for, rather than
  /// a moment off it while the next one loads.
  bool get stale {
    final shown = _shown, wanted = _wanted;
    if (value == null || shown == wanted) return false;
    return shown == null ||
        wanted == null ||
        (shown.$2 - wanted.$2).abs() > _near.inMilliseconds;
  }

  static const _near = Duration(seconds: 30);
  int get cacheBytes => _bytes;
  void _emit(String event, [Map<String, Object?> data = const {}]) =>
      onDiagnostic?.call({'event': event, ...data});
  final _cache = <(String, int), PreviewFrame>{};
  final _positions = <(String, int), Duration>{};
  Duration? framePosition;
  final _misses = <(String, int), DateTime>{};
  Timer? _debounce, _idle;
  (String, int)? _wanted, _shown;

  /// The decoder (a second mpv player) is released after this long without
  /// an extraction; the next hover starts it again.
  static const idleRelease = Duration(minutes: 5);

  /// Failures log once per source; hovering retries them constantly.
  String? _failedSource;
  bool _busy = false, _closed = false;
  int _bytes = 0, _requestSerial = 0;
  int attempts = 0, hits = 0, failures = 0;
  Duration extractionTime = Duration.zero;
  int? lastExtractionMs, lastRequestMs;

  /// Small request-driven counters, sampled by Stats for Nerds when open.
  Map<String, Object?> get metrics => {
    'busy': busy,
    'attempts': attempts,
    'cacheHits': hits,
    'failures': failures,
    'cacheEntries': _cache.length,
    'cacheBytes': cacheBytes,
    'bucketSeconds': bucket.inMilliseconds / 1000,
    'lastExtractionMs': lastExtractionMs,
    'lastRequestMs': lastRequestMs,
    'averageExtractionMs': attempts == 0
        ? null
        : extractionTime.inMicroseconds / 1000 / attempts,
  };

  /// Starts on the latest target shortly. A pointer on the move does not put
  /// it off, or there would be nothing to see until it rests.
  void _schedule() {
    if (_debounce?.isActive ?? false) return;
    _debounce = Timer(const Duration(milliseconds: 180), _run);
  }

  /// Hold the last image from this video until a replacement is ready or
  /// cannot be had.
  void request(Duration? time) {
    if (_closed) return;
    final uri = source();
    final key = time == null || uri == null
        ? null
        : (
            uri,
            time.inMilliseconds ~/
                bucket.inMilliseconds *
                bucket.inMilliseconds,
          );
    if (key == null || (value != null && key.$1 != _shown?.$1)) {
      _clearImage();
    }
    if (key == _wanted) {
      // Retry a target an earlier run skipped, e.g. while playback buffered.
      if (key != null && !_busy && _shown != key) _schedule();
      return;
    }
    _wanted = key;
    _requestSerial++;
    _requested
      ..reset()
      ..start();
    if (key == null) {
      _debounce?.cancel();
      return;
    }
    if (value != null && _shown != key) {
      _emit('retained', {
        'target': key.$2 / 1000,
        'previousTarget': _shown!.$2 / 1000,
      });
    }
    final cached = _cache.remove(key);
    if (cached != null) {
      _cache[key] = cached;
      hits++;
      _emit('cache-hit', {
        'target': key.$2 / 1000,
        'entries': _cache.length,
        'cacheBytes': _bytes,
      });
      _shown = key;
      framePosition = _positions[key];
      value = cached;
      return;
    }
    _schedule();
  }

  Future<void> _run() async {
    if (_closed || _busy) return;
    final key = _wanted;
    if (key == null || _cache.containsKey(key)) {
      return;
    }
    final miss = _misses[key];
    if (miss != null && DateTime.now().difference(miss).inSeconds < 5) {
      return;
    }
    _busy = true;
    final serial = _requestSerial;
    // The old image stays on screen during the debounce and this check.
    // Unknown coverage must not be treated as an unavailable target.
    bool? present;
    final validation = Stopwatch()..start();
    try {
      present = await available?.call(Duration(milliseconds: key.$2));
    } catch (_) {
      present = null;
    }
    if (_closed || serial != _requestSerial || source() != key.$1) {
      _busy = false;
      if (!_closed && _wanted != null) _schedule();
      return;
    }
    _emit('availability', {
      'target': key.$2 / 1000,
      'available': present,
      'validationMs': validation.elapsedMilliseconds,
    });
    if (present == false) {
      _clearImage();
      _busy = false;
      return;
    }
    // What is known to be here takes nothing from playback waiting for data.
    if (present != true && !allowed()) {
      _emit('skipped', {'reason': 'playback-busy'});
      _busy = false;
      _schedule();
      return;
    }
    attempts++;
    final watch = Stopwatch()..start();
    final id = attempts;
    final waitMs = _requested.elapsedMilliseconds;
    _emit('start', {
      'id': id,
      'target': key.$2 / 1000,
      'waitMs': waitMs,
      'bucketMs': bucket.inMilliseconds,
      'retainingPrevious': value != null && _shown != key,
    });
    String? error;
    PreviewFrame? image;
    try {
      image = await _extractor
          .extract(key.$1, Duration(milliseconds: key.$2))
          .timeout(const Duration(seconds: 3));
    } catch (failure) {
      error = failure.runtimeType.toString();
      if (_failedSource != key.$1) {
        _failedSource = key.$1;
        _log.info('Seek preview failed, retrying on later hovers: $failure');
      }
      // Timeout invalidates the decoder before another request can use it.
      await _extractor.dispose();
    }
    if (image == null) {
      if (error == null && _failedSource != key.$1) {
        _failedSource = key.$1;
        _log.info(
          'Seek preview gave no frame, retrying on later hovers: '
          '${_extractor.timings['failureStage'] ?? 'unknown'}',
        );
      }
      await _extractor.dispose();
    }
    extractionTime += watch.elapsed;
    lastExtractionMs = watch.elapsedMilliseconds;
    lastRequestMs = waitMs + lastExtractionMs!;
    _emit('end', {
      'id': id,
      'target': key.$2 / 1000,
      'extractionMs': watch.elapsedMilliseconds,
      'requestMs': waitMs + watch.elapsedMilliseconds,
      'success': image != null,
      'displayed':
          !_closed &&
          image != null &&
          _wanted?.$1 == key.$1 &&
          source() == key.$1,
      'frameSeconds': _extractor.framePosition?.inMilliseconds == null
          ? null
          : _extractor.framePosition!.inMilliseconds / 1000,
      'imageBytes': image?.bytes,
      'error': error,
      ..._extractor.timings,
    });
    if (!_closed && image != null && source() == key.$1) {
      while ((_bytes + image.bytes > 8 * 1024 * 1024 || _cache.length >= 48) &&
          _cache.isNotEmpty) {
        final oldest = _cache.keys.first;
        _positions.remove(oldest);
        final evicted = _cache.remove(oldest)!;
        _bytes -= evicted.bytes;
        PaintingBinding.instance.imageCache.evict(PreviewImage(evicted));
      }
      if (image.bytes <= 8 * 1024 * 1024) {
        _cache[key] = image;
        if (_extractor.framePosition case final position?) {
          _positions[key] = position;
        }
        _bytes += image.bytes;
      }
      // Also once the pointer has moved on: near it beats nothing.
      if (_wanted?.$1 == key.$1 && !_cache.containsKey(_wanted)) {
        _shown = key;
        framePosition = _extractor.framePosition;
        value = image;
      } else if (_wanted == key) {
        _shown = key;
        framePosition = _extractor.framePosition;
        value = image;
      }
    } else {
      failures++;
      if (_misses.length >= 128) _misses.remove(_misses.keys.first);
      _misses[key] = DateTime.now();
      if (_wanted == key) _clearImage();
    }
    _busy = false;
    if (!_closed && _wanted != null && _wanted != key) _schedule();
    _releaseWhenIdle();
  }

  void _releaseWhenIdle() {
    _idle?.cancel();
    if (_closed) return;
    _idle = Timer(idleRelease, () {
      if (_busy || _closed) return;
      _emit('idle-release');
      _extractor.dispose().ignore();
    });
  }

  void _clearImage() {
    _shown = null;
    framePosition = null;
    value = null;
  }

  @override
  void dispose() {
    _closed = true;
    _debounce?.cancel();
    _idle?.cancel();
    for (final image in _cache.values) {
      PaintingBinding.instance.imageCache.evict(PreviewImage(image));
    }
    _cache.clear();
    _positions.clear();
    _extractor.dispose().ignore();
    super.dispose();
  }
}
