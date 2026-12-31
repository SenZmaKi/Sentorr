/// How far one file's audio and subtitles are shifted against its picture.
/// Belongs to the file: another release of the title has its own timing.
class FileDelays {
  const FileDelays({
    this.audio = Duration.zero,
    this.subtitles = Duration.zero,
  });

  static const limit = Duration(seconds: 60);

  /// Bounds the settings file, retaining the most recently changed.
  static const maxFiles = 200;

  /// Positive plays later.
  final Duration audio, subtitles;

  bool get isZero => audio == Duration.zero && subtitles == Duration.zero;

  /// [remembered] with [file]'s set to these, or without it once back in step.
  Map<String, FileDelays> rememberIn(
    Map<String, FileDelays> remembered,
    String file,
  ) {
    final next = {...remembered}..remove(file);
    if (!isZero) next[file] = this;
    while (next.length > maxFiles) {
      next.remove(next.keys.first);
    }
    return Map.unmodifiable(next);
  }

  /// Anything unreadable or past [limit] is no delay.
  factory FileDelays.fromJson(Object? json) {
    if (json is! Map<String, dynamic>) return const FileDelays();
    Duration read(String key) => switch (json[key]) {
      final int ms when ms.abs() <= limit.inMilliseconds => Duration(
        milliseconds: ms,
      ),
      _ => Duration.zero,
    };
    return FileDelays(audio: read('audio'), subtitles: read('subtitles'));
  }

  static Map<String, FileDelays> mapFromJson(Object? json) => {
    if (json is Map<String, dynamic>)
      for (final MapEntry(:key, :value) in json.entries)
        if (FileDelays.fromJson(value) case final delays when !delays.isZero)
          key: delays,
  };

  /// Milliseconds.
  Map<String, dynamic> toJson() => {
    'audio': audio.inMilliseconds,
    'subtitles': subtitles.inMilliseconds,
  };

  @override
  bool operator ==(Object other) =>
      other is FileDelays &&
      other.audio == audio &&
      other.subtitles == subtitles;

  @override
  int get hashCode => Object.hash(audio, subtitles);
}
