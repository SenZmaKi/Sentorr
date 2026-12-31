import '../settings/streaming_settings.dart';

/// How one configuration played one test clip.
class CompatibilityResult {
  const CompatibilityResult({
    required this.config,
    required this.order,
    required this.hardware,
    required this.droppedFrames,
    required this.patternMismatch,
  });

  final VideoCompatibility config;
  final int order;
  final bool hardware;

  /// Null when mpv reported no drop counters, which is not zero drops.
  final int? droppedFrames;
  final bool patternMismatch;

  /// Up to three drops in a short clip can be output startup or jitter.
  bool get _choppy => _sustainedDrops > 0;

  /// Drops beyond jitter, which must not decide between configurations.
  int get _sustainedDrops => (droppedFrames ?? 0) > 3 ? droppedFrames! : 0;

  /// No later candidate can rank above this, as a tie keeps the order.
  bool get unbeatable =>
      hardware && !patternMismatch && droppedFrames != null && !_choppy;

  /// Best first. Every result already played its clip with a valid video
  /// output. Prefer matching pictures, then sustained playback and hardware
  /// decoding: working hardware beats a software path with a marginally
  /// cleaner count. A tie keeps the platform's preferred candidate order.
  static int compare(CompatibilityResult a, CompatibilityResult b) {
    int rank(bool a, bool b) => (a ? 1 : 0).compareTo(b ? 1 : 0);
    for (final comparison in [
      rank(a.patternMismatch, b.patternMismatch),
      rank(a._choppy, b._choppy),
      rank(b.hardware, a.hardware),
      rank(a.droppedFrames == null, b.droppedFrames == null),
      a._sustainedDrops.compareTo(b._sustainedDrops),
    ]) {
      if (comparison != 0) return comparison;
    }
    return a.order.compareTo(b.order);
  }
}

/// The confirmed configuration of each tested format.
typedef DetectedFormats = Map<VideoFormat, VideoCompatibility>;

/// Saves the configuration most formats settled on as the default, and only
/// the formats that differ from it on their own. A format that was not
/// confirmed keeps playing the way it did.
StreamingSettings withDetectedFormats(
  StreamingSettings settings,
  DetectedFormats detected,
) {
  if (detected.isEmpty) return settings;
  final votes = <VideoCompatibility, int>{};
  for (final config in detected.values) {
    votes[config] = (votes[config] ?? 0) + 1;
  }
  final base = votes.entries
      .reduce((best, entry) => entry.value > best.value ? entry : best)
      .key;
  var formats = const VideoFormatOverrides();
  for (final format in VideoFormat.values) {
    final config = detected[format] ?? settings.videoCompatibilityFor(format);
    if (config != base) formats = formats.set(format, config);
  }
  return settings.copyWith(videoCompatibility: base, videoFormats: formats);
}
