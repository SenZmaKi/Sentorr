import 'json.dart';

/// Where intro and credits times come from.
enum SkipSource {
  /// Chapters the release itself names, e.g. "Opening" or "Ending" (MKV).
  chapters,

  /// Audio the episode shares with others of its season.
  audio,

  /// Colourless frames of the playing video near the end.
  video,

  /// Community timestamps from IntroDB (introdb.app).
  introDb,

  /// Community timestamps from TheIntroDB (theintrodb.org), by TMDB id.
  theIntroDb,
}

/// How intros and credits are found and acted on.
class SkipSettings {
  const SkipSettings({
    this.order = defaultOrder,
    this.disabled = const {},
    this.autoSkipIntro = true,
    this.autoPlayNext = true,
    this.autoSkipDelaySeconds = 3,
  });

  /// The release's own chapters, then measurements on the viewer's file;
  /// IntroDB, then TheIntroDB, fill the gaps. IntroDB covers more episodes
  /// of popular series; TheIntroDB more titles.
  static const defaultOrder = [
    SkipSource.chapters,
    SkipSource.audio,
    SkipSource.video,
    SkipSource.introDb,
    SkipSource.theIntroDb,
  ];

  /// Every source, most trusted first, when they disagree.
  final List<SkipSource> order;
  final Set<SkipSource> disabled;

  /// Skip an intro after [autoSkipDelaySeconds] unless the viewer cancels.
  final bool autoSkipIntro;

  /// Start the next episode when the credits countdown ends.
  final bool autoPlayNext;
  final int autoSkipDelaySeconds;

  /// Enabled sources, most trusted first.
  List<SkipSource> get sources => [
    for (final s in order)
      if (!disabled.contains(s)) s,
  ];

  bool enabled(SkipSource source) => !disabled.contains(source);

  SkipSettings copyWith({
    List<SkipSource>? order,
    Set<SkipSource>? disabled,
    bool? autoSkipIntro,
    bool? autoPlayNext,
    int? autoSkipDelaySeconds,
  }) => SkipSettings(
    order: order ?? this.order,
    disabled: disabled ?? this.disabled,
    autoSkipIntro: autoSkipIntro ?? this.autoSkipIntro,
    autoPlayNext: autoPlayNext ?? this.autoPlayNext,
    autoSkipDelaySeconds: autoSkipDelaySeconds ?? this.autoSkipDelaySeconds,
  );

  SkipSettings toggled(SkipSource source, bool on) => copyWith(
    disabled: on ? ({...disabled}..remove(source)) : {...disabled, source},
  );

  /// Unknown names are dropped and a source missing from a saved order is
  /// placed where the default order has it, so a saved order survives
  /// sources being added or removed.
  factory SkipSettings.fromJson(Map<String, dynamic> json) {
    List<SkipSource> names(Object? value) => [
      if (value is List)
        for (final name in value)
          ...SkipSource.values.where((s) => s.name == name),
    ];
    final order = names(json['order']).toSet().toList();
    for (final (i, source) in defaultOrder.indexed) {
      if (!order.contains(source)) {
        order.insert(i.clamp(0, order.length), source);
      }
    }
    return SkipSettings(
      order: order,
      disabled: names(json['disabled']).toSet(),
      autoSkipIntro: jsonBool(json['autoSkipIntro'], true),
      autoPlayNext: jsonBool(json['autoPlayNext'], true),
      autoSkipDelaySeconds: jsonInt(
        json['autoSkipDelaySeconds'],
        3,
        min: 1,
        max: 30,
      ),
    );
  }

  Map<String, dynamic> toJson() => {
    'order': [for (final s in order) s.name],
    'disabled': [for (final s in disabled) s.name],
    'autoSkipIntro': autoSkipIntro,
    'autoPlayNext': autoPlayNext,
    'autoSkipDelaySeconds': autoSkipDelaySeconds,
  };
}
