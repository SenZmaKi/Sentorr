/// Versions of shared data shapes and merge semantics, independent of app builds.
/// Bump the affected version for an incompatible field or merge-rule change.
abstract final class StateFormats {
  static const watch = 2;
  static const following = 2;
  static const lists = 2;
  static const versions = {
    'watch': watch,
    'following': following,
    'lists': lists,
  };

  /// Formats older than [versions] that saved data may still use; their
  /// codecs convert it while reading.
  static const _oldest = {'following': 1, 'lists': 1};

  /// Whether a backup declaring [value] can be read: every format is known
  /// and none is newer than this build's. Peers must match exactly instead,
  /// as they would merge what they receive by their own rules.
  static bool accepts(Object? value) =>
      value is Map &&
      value.length == versions.length &&
      versions.entries.every(
        (entry) => switch (value[entry.key]) {
          final int saved =>
            saved <= entry.value &&
                saved >= (_oldest[entry.key] ?? entry.value),
          _ => false,
        },
      );
}
