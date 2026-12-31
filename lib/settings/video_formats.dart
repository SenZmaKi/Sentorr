import 'package:flutter/foundation.dart';

import 'json.dart';
import 'video_compatibility.dart';

/// Video formats a device may decode differently, each able to have its own
/// playback configuration.
enum VideoFormat {
  h264('H.264'),
  hevc('HEVC'),
  hevc10('HEVC 10-bit'),
  av1('AV1'),
  vp9('VP9');

  const VideoFormat(this.label);
  final String label;

  static final _tenBit = RegExp(
    r'10[ ._-]?bits?\b|\bhi10p?\b|\bmain[ ._-]?10\b|\bhdr(10)?\b|\bhdr10\+|'
    r'\bdv\b|\bdovi\b|dolby[ ._-]?vision',
    caseSensitive: false,
  );

  /// The format of mpv's [codec]. HEVC's bit depth is in [profile], which mpv
  /// only knows once a decoder opens; before that [releaseName] is a hint.
  static VideoFormat? of(
    String codec, {
    String profile = '',
    String? releaseName,
  }) => switch (codec.toLowerCase()) {
    'h264' => h264,
    'av1' => av1,
    'vp9' => vp9,
    'hevc' =>
      (profile.isNotEmpty
              ? profile.contains('10')
              : _tenBit.hasMatch(releaseName ?? ''))
          ? hevc10
          : hevc,
    _ => null,
  };
}

/// Configurations for the formats that depart from the default one.
@immutable
class VideoFormatOverrides {
  const VideoFormatOverrides([this._values = const {}]);

  final Map<VideoFormat, VideoCompatibility> _values;

  bool get isEmpty => _values.isEmpty;
  int get length => _values.length;

  VideoCompatibility? operator [](VideoFormat? format) => _values[format];

  /// Sets [format]'s configuration, or returns it to the default with null.
  VideoFormatOverrides set(VideoFormat format, VideoCompatibility? config) =>
      VideoFormatOverrides({
        for (final entry in _values.entries)
          if (entry.key != format) entry.key: entry.value,
        format: ?config,
      });

  factory VideoFormatOverrides.fromJson(Object? value) {
    final json = jsonObject(value);
    return VideoFormatOverrides({
      for (final format in VideoFormat.values)
        if (json[format.name] is Map<String, dynamic>)
          format: VideoCompatibility.fromJson(json[format.name]),
    });
  }

  Map<String, dynamic> toJson() => {
    for (final entry in _values.entries) entry.key.name: entry.value.toJson(),
  };

  @override
  bool operator ==(Object other) =>
      other is VideoFormatOverrides && mapEquals(_values, other._values);

  @override
  int get hashCode => Object.hashAllUnordered(
    _values.entries.map((e) => Object.hash(e.key, e.value)),
  );
}
