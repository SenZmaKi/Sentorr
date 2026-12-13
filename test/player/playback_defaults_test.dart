import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:sentorr/player/stream/audio_tracks.dart';
import 'package:sentorr/player/stream/subtitles.dart';
import 'package:sentorr/player/stream/torrent_playback.dart';
import 'package:sentorr/settings/playback_preferences.dart';
import 'package:sentorr/settings/streaming_settings.dart';
import 'package:torrent_stream/torrent_stream.dart';

import '../support/audio_player.dart' show AudioPlayer;
import '../support/caption_player.dart' show CaptionPlayer;
import '../support/fake_playback.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('audio default waits for next item despite late discovery', () async {
    final native = AudioPlayer();
    final player = Player(platformPlayer: native);
    var language = 'English';
    final audio = PlaybackAudio(player, preferredLanguage: () => language);
    addTearDown(() async {
      audio.dispose();
      await player.dispose();
    });
    const english = AudioTrack('1', null, 'eng');
    const japanese = AudioTrack('2', null, 'jpn');
    audio.opened();
    language = 'Japanese';
    native.tracks(const [english, japanese]);
    await settlePlayback();
    expect(native.selected.last, english);
    native.tracks(const [english, japanese, AudioTrack('4', null, 'fra')]);
    await settlePlayback();
    expect(native.selected.last, english);
    await audio.reset();
    audio.opened();
    await settlePlayback();
    expect(native.selected.last, japanese);
    audio.choose(english);
    native.tracks(const [english, japanese]);
    await settlePlayback();
    expect(native.selected.last, english);
  });

  test('subtitle default waits for next item despite late discovery', () async {
    final native = CaptionPlayer();
    final player = Player(platformPlayer: native);
    var language = 'English';
    final captions = PlaybackSubtitles(
      player,
      defaultEnabled: true,
      saved: () => null,
      preferredLanguage: () => language,
    );
    addTearDown(() async {
      captions.dispose();
      await player.dispose();
    });
    const english = SubtitleTrack('1', null, 'eng');
    const japanese = SubtitleTrack('2', null, 'jpn');
    captions.opened();
    language = 'Japanese';
    native.state = native.state.copyWith(
      tracks: const Tracks(subtitle: [english, japanese]),
    );
    native.emitTracks();
    await settlePlayback();
    expect(native.selected.last, english);
    native.emitTracks();
    await settlePlayback();
    expect(native.selected.last, english);
    await captions.reset();
    captions.opened();
    await settlePlayback();
    expect(native.selected.last, japanese);
    captions.chooseTrack(english);
    native.emitTracks();
    await settlePlayback();
    expect(native.selected.last, english);
  });

  test(
    'new caption default is read for each item by torrent playback',
    () async {
      final native = CaptionPlayer();
      final player = Player(platformPlayer: native);
      final engine = FakeStreamingEngine();
      var settings = const StreamingSettings(captionsEnabled: false);
      final playback = TorrentPlayback(
        player: player,
        engine: engine,
        configFor: (_) async => TorrentStreamConfig(cacheDirectory: '/tmp'),
        find: (_, _) async => throw UnimplementedError(),
        fetchMetadata: (_, _) async => throw UnimplementedError(),
        outputReady: () async {},
        bufferSettings: () => settings,
      );
      addTearDown(() async {
        playback.dispose();
        await player.dispose();
        await engine.updates.close();
      });
      playback.subtitles.opened();
      expect(playback.subtitles.enabled, false);
      settings = settings.copyWith(captionsEnabled: true);
      expect(playback.subtitles.enabled, false);
      await playback.subtitles.reset();
      playback.subtitles.opened();
      expect(playback.subtitles.enabled, true);
      settings = settings.copyWith(captionsEnabled: false);
      expect(playback.subtitles.enabled, true);
      await playback.subtitles.reset();
      playback.subtitles.opened();
      expect(playback.subtitles.enabled, false);
    },
  );

  test(
    'saved item caption intent still overrides a changed global default',
    () async {
      final player = Player(platformPlayer: CaptionPlayer());
      var enabled = false;
      final captions = PlaybackSubtitles(
        player,
        defaultEnabledForItem: () => enabled,
        saved: () => const ItemPlaybackPreferences(captionsEnabled: false),
      );
      addTearDown(() async {
        captions.dispose();
        await player.dispose();
      });
      captions.opened();
      enabled = true;
      await captions.reset();
      captions.opened();
      expect(captions.enabled, false);
    },
  );

  test(
    'restore prefers chosen audio ID when descriptions are identical',
    () async {
      final native = AudioPlayer();
      final player = Player(platformPlayer: native);
      final audio = PlaybackAudio(
        player,
        preferredLanguage: () => 'Japanese',
        saved: () => const TrackPreference('3', null, 'eng'),
      );
      addTearDown(() async {
        audio.dispose();
        await player.dispose();
      });
      const chosen = AudioTrack('3', null, 'eng');
      native.tracks(const [AudioTrack('2', null, 'eng'), chosen]);
      audio.opened();
      await settlePlayback();
      expect(native.selected.last, chosen);
      await audio.reset();
      // Another release reuses ID 3 for another language. Metadata wins.
      native.tracks(const [
        AudioTrack('3', null, 'jpn'),
        AudioTrack('7', null, 'eng'),
      ]);
      audio.opened();
      await settlePlayback();
      expect(native.selected.last.id, '7');
    },
  );

  test(
    'restore prefers chosen subtitle ID without accepting mismatched metadata',
    () async {
      final native = CaptionPlayer();
      final player = Player(platformPlayer: native);
      final captions = PlaybackSubtitles(
        player,
        saved: () => const ItemPlaybackPreferences(
          captionsEnabled: true,
          subtitle: TrackPreference('3', null, 'eng'),
        ),
      );
      addTearDown(() async {
        captions.dispose();
        await player.dispose();
      });
      const chosen = SubtitleTrack('3', null, 'eng');
      native.state = native.state.copyWith(
        tracks: const Tracks(
          subtitle: [SubtitleTrack('2', null, 'eng'), chosen],
        ),
      );
      captions.opened();
      await settlePlayback();
      expect(native.selected.last, chosen);
      await captions.reset();
      native.state = native.state.copyWith(
        tracks: const Tracks(
          subtitle: [
            SubtitleTrack('3', null, 'jpn'),
            SubtitleTrack('7', null, 'eng'),
          ],
        ),
      );
      captions.opened();
      await settlePlayback();
      expect(native.selected.last.id, '7');
    },
  );
}
