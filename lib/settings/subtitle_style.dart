import 'json.dart';

/// What sits behind the text of a subtitle, keeping it legible.
enum SubtitleBackground {
  box('Box'),
  outline('Outline'),
  none('None');

  const SubtitleBackground(this.label);
  final String label;
}

/// Who draws subtitles. Auto leaves plain text to the app, and what carries
/// its own look to mpv.
enum SubtitleRenderer {
  auto('Auto'),
  app('App'),
  native('Native');

  const SubtitleRenderer(this.label);
  final String label;
}

/// How subtitles look on this device, whatever draws them. The defaults are
/// the app's own look; each value maps to one of mpv's: [scale] to
/// `sub-scale`, [position] to `sub-pos` and [background] to
/// `sub-border-style`.
class SubtitleStyle {
  const SubtitleStyle({
    this.scale = 100,
    this.position = lowest,
    this.background = SubtitleBackground.box,
  });

  static const minScale = 50, maxScale = 200, scaleStep = 10;

  /// [position]'s range: its usual place, and halfway up the picture.
  static const lowest = 100, highest = 50, positionStep = 5;

  /// Percent of the usual size, which follows the picture's height.
  final int scale;

  /// How far down the picture, in percent of its height; less is higher.
  final int position;
  final SubtitleBackground background;

  /// Percent of the picture's height above the usual place.
  int get raised => lowest - position;

  /// What [position] is called, e.g. `+10%`.
  static String positionLabel(int position) =>
      position == lowest ? 'Bottom' : '+${lowest - position}%';

  SubtitleStyle copyWith({
    int? scale,
    int? position,
    SubtitleBackground? background,
  }) => SubtitleStyle(
    scale: scale ?? this.scale,
    position: position ?? this.position,
    background: background ?? this.background,
  );

  /// One step larger, or smaller when [steps] is negative.
  SubtitleStyle resized(int steps) =>
      copyWith(scale: (scale + steps * scaleStep).clamp(minScale, maxScale));

  /// One step higher, or lower when [steps] is negative.
  SubtitleStyle raisedBy(int steps) => copyWith(
    position: (position - steps * positionStep).clamp(highest, lowest),
  );

  factory SubtitleStyle.fromJson(Object? value) {
    final json = jsonObject(value);
    const d = SubtitleStyle();
    return SubtitleStyle(
      scale: jsonInt(json['scale'], d.scale, min: minScale, max: maxScale),
      position: jsonInt(
        json['position'],
        d.position,
        min: highest,
        max: lowest,
      ),
      background: jsonEnum(
        SubtitleBackground.values,
        json['background'],
        d.background,
      ),
    );
  }

  Map<String, dynamic> toJson() => {
    'scale': scale,
    'position': position,
    'background': background.name,
  };

  @override
  bool operator ==(Object other) =>
      other is SubtitleStyle &&
      other.scale == scale &&
      other.position == position &&
      other.background == background;

  @override
  int get hashCode => Object.hash(scale, position, background);
}
