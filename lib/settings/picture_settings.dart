import 'package:flutter/foundation.dart';

import 'json.dart';

/// How the picture fills the player when their shapes differ.
enum PictureSize {
  /// All of it, with bars beside or above.
  fit('Fit'),

  /// No bars; what does not fit is cropped.
  fill('Fill'),

  /// No bars and nothing cropped, but out of shape.
  stretch('Stretch');

  const PictureSize(this.label);
  final String label;

  PictureSize get next => values[(index + 1) % values.length];
}

/// The shape to show a video in, for files that carry the wrong one.
enum PictureAspect {
  original('Original', null),
  sixteenNine('16:9', 16 / 9),
  fourThree('4:3', 4 / 3),
  flat('1.85:1', 1.85),
  scope('2.39:1', 2.39);

  const PictureAspect(this.label, this.ratio);
  final String label;

  /// Width over height; null keeps the file's own.
  final double? ratio;
}

/// When interlaced video, as old broadcasts and discs have, is smoothed.
enum Deinterlacing {
  auto('Auto', 'auto'),
  on('On', 'yes'),
  off('Off', 'no');

  const Deinterlacing(this.label, this.mpv);
  final String label;

  /// mpv's `deinterlace` value.
  final String mpv;
}

/// What one movie or series needs, whichever device plays it.
@immutable
class TitlePicture {
  const TitlePicture({this.aspect = PictureAspect.original, this.zoom = 100});

  static const minZoom = 100, maxZoom = 200, zoomStep = 5;

  final PictureAspect aspect;

  /// Percent of the size the picture would otherwise have.
  final int zoom;

  TitlePicture copyWith({PictureAspect? aspect, int? zoom}) => TitlePicture(
    aspect: aspect ?? this.aspect,
    zoom: (zoom ?? this.zoom).clamp(minZoom, maxZoom),
  );

  factory TitlePicture.fromJson(Object? value) {
    final json = jsonObject(value);
    return TitlePicture(
      aspect: jsonEnum(
        PictureAspect.values,
        json['aspect'],
        PictureAspect.original,
      ),
      zoom: jsonInt(json['zoom'], minZoom, min: minZoom, max: maxZoom),
    );
  }

  Map<String, dynamic> toJson() => {'aspect': aspect.name, 'zoom': zoom};

  @override
  bool operator ==(Object other) =>
      other is TitlePicture && aspect == other.aspect && zoom == other.zoom;

  @override
  int get hashCode => Object.hash(aspect, zoom);
}

/// How pictures are shown: for everything, and for the [titles] that need
/// something of their own, by movie or series id.
class PictureSettings {
  const PictureSettings({
    this.size = PictureSize.fit,
    this.deinterlacing = Deinterlacing.auto,
    this.titles = const {},
  });

  static const maxTitles = 200;

  final PictureSize size;
  final Deinterlacing deinterlacing;
  final Map<String, TitlePicture> titles;

  TitlePicture titled(String? id) => titles[id] ?? const TitlePicture();

  PictureSettings copyWith({
    PictureSize? size,
    Deinterlacing? deinterlacing,
    Map<String, TitlePicture>? titles,
  }) => PictureSettings(
    size: size ?? this.size,
    deinterlacing: deinterlacing ?? this.deinterlacing,
    titles: titles ?? this.titles,
  );

  /// Keeps the most recently changed titles, so the settings file stays small.
  PictureSettings withTitle(String id, TitlePicture picture) {
    final next = {...titles}..remove(id);
    if (picture != const TitlePicture()) next[id] = picture;
    while (next.length > maxTitles) {
      next.remove(next.keys.first);
    }
    return copyWith(titles: Map.unmodifiable(next));
  }

  factory PictureSettings.fromJson(Object? value) {
    final json = jsonObject(value);
    return PictureSettings(
      size: jsonEnum(PictureSize.values, json['size'], PictureSize.fit),
      deinterlacing: jsonEnum(
        Deinterlacing.values,
        json['deinterlacing'],
        Deinterlacing.auto,
      ),
      titles: {
        for (final MapEntry(:key, :value) in jsonObject(json['titles']).entries)
          if (value is Map<String, dynamic>) key: TitlePicture.fromJson(value),
      },
    );
  }

  Map<String, dynamic> toJson() => {
    'size': size.name,
    'deinterlacing': deinterlacing.name,
    'titles': titles.map((id, picture) => MapEntry(id, picture.toJson())),
  };
}
