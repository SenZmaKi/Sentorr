import 'dart:async';

import 'package:media_kit/media_kit.dart';

import 'fake_playback.dart';

class CaptionPlayer extends FakePlayback {
  final selected = <SubtitleTrack>[];
  void emitTracks() => tracksController.add(state.tracks);
  Completer<void>? gate;
  @override
  Future<void> setSubtitleTrack(SubtitleTrack track) async {
    selected.add(track);
    await gate?.future;
    state = state.copyWith(track: state.track.copyWith(subtitle: track));
  }
}
