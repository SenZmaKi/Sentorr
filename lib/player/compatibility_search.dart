import '../settings/streaming_settings.dart';
import 'compatibility_probe.dart';

typedef CompatibilityTest =
    Future<Map<CompatibilityClip, CompatibilityResult>?> Function(
      VideoCompatibility config,
      int order,
      List<CompatibilityClip> clips,
    );

/// Finds the best configuration for each clip, trying the preferred ones
/// first and only going on with clips that a later one could still play
/// better. Rejecting a result resumes the search where it stopped.
class CompatibilitySearch {
  CompatibilitySearch({
    required this.candidates,
    required this._test,
    required this._stopped,
    List<CompatibilityClip> clips = CompatibilityClip.values,
  }) : _results = {for (final clip in clips) clip: []},
       _next = {for (final clip in clips) clip: 0};

  final List<VideoCompatibility> candidates;
  final CompatibilityTest _test;
  final bool Function() _stopped;

  /// Best first; a clip leaves once it is accepted or has nothing left.
  final Map<CompatibilityClip, List<CompatibilityResult>> _results;
  final Map<CompatibilityClip, int> _next;

  bool _searching(CompatibilityClip clip) =>
      _next[clip]! < candidates.length &&
      !(_results[clip]!.firstOrNull?.unbeatable ?? false);

  /// The best configuration of the first clip still open, with every clip
  /// that shares it; null when nothing is left to confirm.
  Future<(CompatibilityResult, List<CompatibilityClip>)?> next() async {
    while (!_stopped()) {
      final open = _results.keys.where(_searching).toList();
      if (open.isEmpty) break;
      final order = open
          .map((clip) => _next[clip]!)
          .reduce((a, b) => a < b ? a : b);
      final clips = [
        for (final clip in open)
          if (_next[clip] == order) clip,
      ];
      final played = await _test(candidates[order], order, clips);
      for (final clip in clips) {
        _next[clip] = order + 1;
        if (played?[clip] case final result?) {
          _results[clip]!
            ..add(result)
            ..sort(CompatibilityResult.compare);
        }
      }
    }
    if (_stopped()) return null;
    _results.removeWhere((_, results) => results.isEmpty);
    final best = _results.values.firstOrNull?.first;
    if (best == null) return null;
    return (
      best,
      [
        for (final MapEntry(key: clip, value: results) in _results.entries)
          if (results.first.config == best.config) clip,
      ],
    );
  }

  void accept(CompatibilityClip clip) => _results.remove(clip);

  void reject(CompatibilityClip clip) => _results[clip]?.removeAt(0);
}
