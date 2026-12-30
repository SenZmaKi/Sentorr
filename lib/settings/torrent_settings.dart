import '../torrents/models.dart';
import 'json.dart';

/// How a torrent is chosen when the viewer presses Play.
class TorrentSettings {
  const TorrentSettings({
    this.preferredResolution = 1080,
    this.languages = const {},
    this.reviewExactMatches = true,
    this.countDownToPlay = true,
    this.autoActionDelaySeconds = 4,
    this.minimumSeeders = 1,
    this.includeBatchCandidates = true,
  });

  static const resolutions = [2160, 1080, 720, 480];
  static const minAutoActionDelay = 1, maxAutoActionDelay = 30;

  final int preferredResolution;

  /// Audio languages a release must confirm; empty accepts any.
  final Set<String> languages;

  /// Show an exact match before it plays. Close matches and misses always
  /// ask the viewer.
  final bool reviewExactMatches;

  /// Whether a prompt to play goes ahead on its own after
  /// [autoActionDelay]; off, it waits for the viewer. Downloads have their
  /// own, `DownloadPreferences.countDown`.
  final bool countDownToPlay;

  /// How long a prompt that counts down waits before going ahead with its suggestion: an
  /// exact match playing or downloading, or a paired device's copy being
  /// played or copied.
  final int autoActionDelaySeconds;

  /// Releases with fewer seeders are never offered.
  final int minimumSeeders;
  final bool includeBatchCandidates;

  Duration get autoActionDelay => Duration(seconds: autoActionDelaySeconds);

  TorrentSettings copyWith({
    int? preferredResolution,
    Set<String>? languages,
    bool? reviewExactMatches,
    bool? countDownToPlay,
    int? autoActionDelaySeconds,
    int? minimumSeeders,
    bool? includeBatchCandidates,
  }) => TorrentSettings(
    preferredResolution: preferredResolution ?? this.preferredResolution,
    languages: languages ?? this.languages,
    reviewExactMatches: reviewExactMatches ?? this.reviewExactMatches,
    countDownToPlay: countDownToPlay ?? this.countDownToPlay,
    autoActionDelaySeconds:
        autoActionDelaySeconds ?? this.autoActionDelaySeconds,
    minimumSeeders: minimumSeeders ?? this.minimumSeeders,
    includeBatchCandidates:
        includeBatchCandidates ?? this.includeBatchCandidates,
  );

  factory TorrentSettings.fromJson(Map<String, dynamic> json) {
    final resolution = json['preferredResolution'];
    final languages = json['languages'];
    return TorrentSettings(
      // An int check first: 1080.0 equals 1080 but cannot be cast to int.
      preferredResolution: resolution is int && resolutions.contains(resolution)
          ? resolution
          : 1080,
      languages: languages is List
          ? {
              for (final l in languages)
                if (l is String && l.trim().isNotEmpty) l.trim(),
            }
          : const {},
      reviewExactMatches: jsonBool(json['reviewExactMatches'], true),
      countDownToPlay: jsonBool(json['countDownToPlay'], true),
      autoActionDelaySeconds: jsonInt(
        // Saved as autoPlayDelaySeconds before it timed every prompt.
        json['autoActionDelaySeconds'] ?? json['autoPlayDelaySeconds'],
        4,
        min: minAutoActionDelay,
        max: maxAutoActionDelay,
      ),
      minimumSeeders: jsonInt(json['minimumSeeders'], 1, min: 1),
      includeBatchCandidates: jsonBool(json['includeBatchCandidates'], true),
    );
  }

  Map<String, dynamic> toJson() => {
    'preferredResolution': preferredResolution,
    'languages': languages.toList(),
    'reviewExactMatches': reviewExactMatches,
    'countDownToPlay': countDownToPlay,
    'autoActionDelaySeconds': autoActionDelaySeconds,
    'minimumSeeders': minimumSeeders,
    'includeBatchCandidates': includeBatchCandidates,
  };
}

/// Which torrent sites are searched. Sources are listed as disabled so one
/// added in a later version starts enabled.
class SourceSettings {
  const SourceSettings({this.disabled = const {}});

  final Set<TorrentSourceId> disabled;

  bool enabled(TorrentSourceId id) => !disabled.contains(id);

  SourceSettings toggled(TorrentSourceId id, bool enabled) => SourceSettings(
    disabled: enabled ? ({...disabled}..remove(id)) : {...disabled, id},
  );

  factory SourceSettings.fromJson(Map<String, dynamic> json) {
    final disabled = json['disabled'];
    return SourceSettings(
      disabled: disabled is List
          ? {
              for (final name in disabled)
                ?TorrentSourceId.values
                    .where((v) => v.name == name)
                    .firstOrNull,
            }
          : const {},
    );
  }

  Map<String, dynamic> toJson() => {
    'disabled': [for (final id in disabled) id.name],
  };
}
