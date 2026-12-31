import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:sentorr/player/handoff_settings.dart';
import 'package:sentorr/player/track_selection.dart';
import 'package:sentorr/settings/file_delays.dart';
import 'package:sentorr/settings/picture_settings.dart';
import 'package:sentorr/settings/playback_preferences.dart';
import 'package:sentorr/settings/sound_settings.dart';
import 'package:sentorr/player/stream/audio_tracks.dart';
import 'package:sentorr/player/stream/subtitles.dart';

import '../support/audio_player.dart' show AudioPlayer;
import '../support/caption_player.dart' show CaptionPlayer;
import '../support/fake_playback.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const intent = HandoffSettings(
    volume: 175,
    speed: 1.25,
    item: ItemPlaybackPreferences(
      audio: TrackPreference('2', 'Japanese', 'jpn'),
      subtitle: TrackPreference('3', 'English SDH', 'eng'),
      captionsEnabled: true,
    ),
  );
  test('handoff merges only this title and current playback controls', () {
    final decoded = HandoffSettings.decode(intent.toJson())!;
    final local = PlaybackPreferences(
      items: {'other': const ItemPlaybackPreferences(captionsEnabled: false)},
    );
    final next = decoded.applyTo(local, 'movie');
    expect(next.volume, 175);
    expect(next.speed, 1.25);
    expect(next.items['movie']!.subtitle!.title, 'English SDH');
    expect(next.items['other'], same(local.items['other']));
    expect(HandoffSettings.decode(null), isNull);
  });
  test('delays reach the same file; an older device leaves them alone', () {
    const here = FileDelays(audio: Duration(seconds: 1));
    const there = FileDelays(subtitles: Duration(milliseconds: -300));
    const local = PlaybackPreferences(delays: {'a:0': here, 'b:0': here});
    PlaybackPreferences receive(Map<String, dynamic> json) =>
        HandoffSettings.decode(json)!.applyTo(local, 'movie', file: 'a:0');
    final sent = HandoffSettings(
      volume: 100,
      speed: 1.05,
      item: intent.item,
      delays: there,
    ).toJson();
    expect(receive(sent).delays, {'a:0': there, 'b:0': here});
    expect(receive(sent).speed, 1.05);
    expect(receive({...sent, 'delays': const FileDelays().toJson()}).delays, {
      'b:0': here,
    });
    expect(receive(intent.toJson()).delays, local.delays);
    expect(receive({...sent, 'delays': 'late'}).delays, local.delays);
  });
  test('a title brings its shape and zoom, never how the screen is filled', () {
    const local = PlaybackPreferences(
      picture: PictureSettings(
        size: PictureSize.fill,
        deinterlacing: Deinterlacing.off,
        titles: {'tt1': TitlePicture(zoom: 150)},
      ),
    );
    HandoffSettings sent(TitlePicture? picture) => HandoffSettings.decode(
      HandoffSettings(
        volume: 100,
        speed: 1,
        item: const ItemPlaybackPreferences(),
        picture: picture,
      ).toJson(),
    )!;
    PictureSettings applied(TitlePicture? picture) =>
        sent(picture).applyTo(local, 'tt101', titleId: 'tt1').picture;

    const chosen = TitlePicture(aspect: PictureAspect.fourThree, zoom: 110);
    expect(applied(chosen).titles, {'tt1': chosen});
    expect(applied(chosen).size, PictureSize.fill);
    expect(applied(chosen).deinterlacing, Deinterlacing.off);
    // Unchanged there is unchanged here; an older peer says nothing.
    expect(applied(const TitlePicture()).titles, isEmpty);
    expect(sent(null).toJson(), isNot(contains('picture')));
    expect(applied(null).titled('tt1').zoom, 150);
    expect(
      HandoffSettings.decode({...intent.toJson(), 'picture': 'newer'})!.picture,
      isNull,
    );
  });
  test('handoff leaves how this device sounds alone', () {
    const sound = SoundSettings(
      nightMode: true,
      channels: SoundChannels.stereo,
      device: SoundDevice('wasapi/tv', 'TV'),
    );
    expect(intent.toJson().keys, isNot(contains('sound')));
    final next = HandoffSettings.decode(intent.toJson())!
        .applyTo(const PlaybackPreferences(sound: sound), 'movie');
    expect(next.sound, sound);
  });
  test('rejects invalid transferred speed and volume', () {
    for (final fields in [
      {'speed': 0},
      {'speed': double.nan},
      {'volume': 201},
    ]) {
      expect(
        () => HandoffSettings.decode({...intent.toJson(), ...fields}),
        throwsFormatException,
      );
    }
  });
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
        saved: () => intent.item.audio,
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
