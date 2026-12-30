import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:logging/logging.dart';
import 'package:media_kit/media_kit.dart';

import '../track_labels.dart';
import '../../settings/playback_preferences.dart';

/// Applies a language default once tracks arrive. Manual choices own the
/// current file; numeric track IDs are never carried into the next file.
class PlaybackAudio {
  PlaybackAudio(
    this.player, {
    required this.preferredLanguage,
    this.saved,
    this.onChoose,
  }) {
    _tracks = player.stream.tracks.listen((_) => _applyDefault());
  }

  final Player player;
  final TrackPreference? Function()? saved;
  final void Function(TrackPreference)? onChoose;
  final String Function() preferredLanguage;
  late final StreamSubscription<Tracks> _tracks;
  bool _opened = false, _explicit = false;
  int _generation = 0;
  String? _applied;
  String? _language;
  TrackPreference? _preference;
  Future<void> _commands = Future.value();

  /// The viewer's last choice, when the player refused it.
  final failed = ValueNotifier<String?>(null);

  void opened() {
    _language = trackLanguage(preferredLanguage(), null);
    _preference = saved?.call();
    _opened = true;
    _applyDefault();
  }

  Future<void> reset() {
    _generation++;
    _opened = _explicit = false;
    failed.value = null;
    _applied = null;
    _language = null;
    _preference = null;
    // Restore native default selection before opening another file.
    _select(AudioTrack.auto());
    return _commands;
  }

  void choose(AudioTrack track) {
    _explicit = true;
    failed.value = null;
    _select(track, chosen: true);
  }

  void _applyDefault() {
    if (!_opened || _explicit) return;
    final preference = _preference;
    if (preference?.id == 'no') {
      if (_applied != 'no') _select(AudioTrack.no());
      return;
    }
    final matches = player.state.tracks.audio
        .where(
          (t) =>
              t.id != 'auto' &&
              t.id != 'no' &&
              preference?.matches(t.id, t.title, t.language) == true,
        )
        .toList();
    final restored =
        matches.where((t) => t.id == preference?.id).firstOrNull ??
        matches.firstOrNull;
    if (restored != null) {
      if (restored.id != _applied) _select(restored);
      return;
    }
    final language = _language;
    if (language == null) return;
    final match = player.state.tracks.audio
        .where(
          (t) =>
              t.id != 'auto' &&
              t.id != 'no' &&
              trackLanguage(t.title, t.language) == language,
        )
        .firstOrNull;
    if (match != null && match.id != _applied) _select(match);
  }

  /// Only a choice the player took is remembered for the next time.
  void _select(AudioTrack track, {bool chosen = false}) {
    _applied = track.id;
    final generation = _generation;
    _commands = _commands.then((_) async {
      if (generation != _generation || _applied != track.id) return;
      try {
        await player.setAudioTrack(track);
        if (!chosen) return;
        if (await _refused(track)) throw StateError('still on another track');
        if (generation == _generation && _applied == track.id) {
          onChoose?.call(
            TrackPreference(track.id, track.title, track.language),
          );
        }
      } on Object catch (error) {
        Logger('sentorr.player.tracks').info(
          'Could not select audio ${track.id} (${track.language}): $error',
        );
        if (generation == _generation && _applied == track.id) {
          _applied = null;
          if (chosen) failed.value = track.id;
        }
      }
    });
  }

  /// libmpv declines a track without an error; its selection tells.
  Future<bool> _refused(AudioTrack track) async {
    final native = player.platform;
    if (native is! NativePlayer) return false;
    final selected = await native
        .getProperty('aid')
        .timeout(const Duration(seconds: 1), onTimeout: () => '');
    return selected.isNotEmpty && selected != track.id;
  }

  void dispose() {
    _generation++;
    unawaited(_tracks.cancel());
    failed.dispose();
  }
}
