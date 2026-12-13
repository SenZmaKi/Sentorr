import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import '../player/models.dart';
import '../settings/skip_settings.dart';
import 'detect/chapters.dart';
import 'detect/ffmpeg_audio.dart';
import 'introdb.dart';
import 'theintrodb.dart';
import 'item_run.dart';
import 'models.dart';
import 'screenshots.dart';
import 'store.dart';

/// What detection needs from the player, so it can be tested without one.
abstract interface class SkipPlayback {
  Stream<Duration> get positions;
  Duration get duration;

  /// The requested item has finished opening; old media can still emit
  /// positions while its replacement is being prepared.
  bool readyFor(PlaybackItem item);

  /// Stable identity of the opened file/cut, independent of loopback ports.
  String? get mediaKey;

  /// A file path or URL FFmpeg can read, or null while there is none.
  String? get source;

  /// Whether every byte for [start]–[end] seconds is already here, so
  /// decoding never reads an undownloaded region as silence.
  bool downloaded(double start, double end);

  FrameSampler? sampler();

  /// The file's chapters, empty when it has none.
  Future<List<FileChapter>> chapters();
}

typedef AudioDecoder = Future<Int16List> Function(
  String source,
  double start,
  double seconds,
);

/// Finds the intro and credits of whatever is playing, from the sources the
/// viewer enabled, and publishes them as [segments].
class SkipDetection {
  SkipDetection({
    required this.store,
    required this.introDb,
    this.theIntroDb,
    required this.settings,
    required this.playback,
    this.decode = decodeAudio,
  });

  final SkipStore store;
  final IntroDbClient introDb;

  /// Null in builds without a TMDB token.
  final TheIntroDbClient? theIntroDb;
  final SkipSettings Function() settings;
  final SkipPlayback playback;
  final AudioDecoder decode;

  final segments = ValueNotifier(const EpisodeSegments());
  ItemRun? _run;

  bool get ready => _run?.ready ?? false;

  /// Starts over for [item], or stops when it is null.
  void follow(PlaybackItem? item, {bool force = false}) {
    if (!force && item != null && item.id == _run?.item.id) return;
    _run?.close();
    segments.value = const EpisodeSegments();
    _run = item == null ? null : (ItemRun(this, item)..start());
  }

  /// Re-applies the viewer's source order and switches.
  void settingsChanged() => _run?.settingsChanged();

  /// What each source is doing for the current item, for Stats for Nerds.
  Map<String, String> get status => {
    ...?_run?.status,
    'Using': describeSegments(segments.value),
  };

  void dispose() {
    _run?.close();
    _run = null;
    segments.dispose();
  }
}
