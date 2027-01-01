import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:sentorr/player/track_selection.dart';
import 'package:sentorr/settings/playback_preferences.dart';
import 'package:sentorr/player/stream/audio_tracks.dart';
import 'package:sentorr/player/stream/subtitles.dart';

import '../support/audio_player.dart' show AudioPlayer;
import '../support/caption_player.dart' show CaptionPlayer;
import '../support/fake_playback.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('automatic audio transfers the track mpv actually selected', () async {
    final selected = await resolveAudioSelection(AudioTrack.auto(), const [
      AudioTrack('1', 'English', 'eng'),
      AudioTrack('2', 'Japanese', 'jpn'),
    ], readNativeId: () async => '1');
    expect(selected?.title, 'English');
    expect(selected?.id, '1');
    final muted = await resolveAudioSelection(
      AudioTrack.no(),
      const [],
      readNativeId: () async => null,
    );
    expect(muted?.id, 'no');
  });

  test(
    'native selection overrides an explicit requested audio track',
    () async {
      const english = AudioTrack('3', null, 'eng');
      const russian = AudioTrack('1', null, 'rus');
      final selected = await resolveAudioSelection(english, const [
        english,
        russian,
      ], readNativeId: () async => '1');
      expect(selected, russian);
      expect(
        await resolveAudioSelection(english, const [
          english,
          russian,
        ], readNativeId: () async => 'no'),
        AudioTrack.no(),
      );
    },
  );

  test(
    'audio restore matches description when native IDs differ on receiver',
    () async {
      final native = AudioPlayer();
      final player = Player(platformPlayer: native);
      final audio = PlaybackAudio(
        player,
        preferredLanguage: () => 'English',
        saved: () => const TrackPreference('2', 'Japanese', 'jpn'),
      );
      audio.opened();
      native.tracks(const [
        AudioTrack('2', 'English', 'eng'),
        AudioTrack('7', 'Japanese', 'jpn'),
      ]);
      await settlePlayback();
      expect(native.selected.last.id, '7');
      audio.dispose();
      await player.dispose();
    },
  );
  test(
    'sidecar text is restored without persisting the text as a track ID',
    () async {
      final native = CaptionPlayer();
      final player = Player(platformPlayer: native);
      var saved = false;
      final captions = PlaybackSubtitles(
        player,
        onChoose: ({subtitle, enabled}) {
          saved = true;
        },
      );
      captions.opened();
      captions.restoreExternal(
        '1\n00:00:00,000 --> 00:00:04,000\nHello\n',
        title: 'English',
        enabled: true,
      );
      await settlePlayback();
      expect(native.selected.last.data, true);
      expect(native.selected.last.id, contains('Hello'));
      expect(captions.enabled, true);
      expect(saved, false);
      captions.off();
      expect(captions.visible, false);
      captions.dispose();
      await player.dispose();
    },
  );
}
