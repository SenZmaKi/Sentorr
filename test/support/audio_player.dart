import 'package:media_kit/media_kit.dart';

import 'fake_playback.dart';

class AudioPlayer extends FakePlayback {
  final selected = <AudioTrack>[];
  void tracks(List<AudioTrack> audio) {
    state = state.copyWith(tracks: Tracks(audio: audio));
    tracksController.add(state.tracks);
  }

  @override
  Future<void> setAudioTrack(AudioTrack track) async {
    selected.add(track);
    state = state.copyWith(track: state.track.copyWith(audio: track));
  }
}
