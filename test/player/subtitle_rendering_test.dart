import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:sentorr/player/stream/subtitles.dart';
import 'package:sentorr/player/subtitle_rendering.dart';
import 'package:sentorr/settings/subtitle_style.dart';

import '../support/caption_player.dart';
import '../support/fake_playback.dart';

const _srt = SubtitleTrack('1', null, 'eng', codec: 'subrip');
const _ass = SubtitleTrack('2', null, 'eng', codec: 'ass');
const _pgs = SubtitleTrack('3', null, 'eng', codec: 'hdmv_pgs_subtitle');

void main() {
  late Player player;
  late PlaybackSubtitles captions;
  late Map<String, String> mpv;
  var direct = false;
  var renderer = SubtitleRenderer.auto;

  SubtitleRendering rendering() {
    final rendering = SubtitleRendering(
      player,
      captions,
      direct: () => direct,
      renderer: () => renderer,
      write: (name, value) async => mpv[name] = value,
    );
    addTearDown(rendering.dispose);
    return rendering;
  }

  void file(List<SubtitleTrack> tracks) {
    final native = CaptionPlayer();
    native.state = native.state.copyWith(tracks: Tracks(subtitle: tracks));
    player = Player(platformPlayer: native);
    captions = PlaybackSubtitles(player, preferredLanguage: () => 'English');
    addTearDown(captions.dispose);
  }

  setUp(() {
    direct = false;
    renderer = SubtitleRenderer.auto;
    mpv = {};
    file(const [_srt, _ass, _pgs]);
  });

  test('each kind of track goes to what can draw it', () async {
    final r = rendering();
    captions.opened();
    Future<(SubtitleOutput, String?)> choose(SubtitleTrack track) async {
      captions.chooseTrack(track);
      await settlePlayback();
      return (r.output, mpv['sub-visibility']);
    }

    expect(await choose(_srt), (SubtitleOutput.app, 'no'));
    expect(await choose(_ass), (SubtitleOutput.native, 'yes'));
    expect(await choose(_pgs), (SubtitleOutput.native, 'yes'));
    renderer = SubtitleRenderer.app;
    expect(await choose(_ass), (SubtitleOutput.app, 'no'));
    // The app has no way to draw a picture, whatever was chosen.
    expect(await choose(_pgs), (SubtitleOutput.native, 'yes'));
    renderer = SubtitleRenderer.native;
    expect(await choose(_srt), (SubtitleOutput.native, 'yes'));
    direct = true;
    expect(await choose(_ass), (SubtitleOutput.app, 'no'));
    expect(await choose(_pgs), (SubtitleOutput.unavailable, 'no'));
  });

  test('turning captions off hides what mpv draws', () async {
    rendering();
    captions.opened();
    captions.chooseTrack(_ass);
    await settlePlayback();
    expect(mpv['sub-visibility'], 'yes');
    captions.off();
    await settlePlayback();
    expect(mpv['sub-visibility'], 'no');
    captions.on();
    await settlePlayback();
    expect(mpv['sub-visibility'], 'yes');
  });

  test('follows a video that leaves Direct surface partway', () async {
    direct = true;
    final r = rendering();
    captions.opened();
    captions.chooseTrack(_pgs);
    await settlePlayback();
    expect(r.output, SubtitleOutput.unavailable);
    direct = false;
    r.update();
    await settlePlayback();
    expect(r.output, SubtitleOutput.native);
    expect(mpv['sub-visibility'], 'yes');
  });

  test('Direct surface starts on a track it can show', () async {
    file(const [_pgs, _srt]);
    direct = true;
    rendering();
    captions.opened();
    captions.on();
    expect(captions.embeddedTrack, _srt);
  });

  test('a picture track is still chosen when it is all there is', () async {
    file(const [_pgs]);
    direct = true;
    rendering();
    captions.opened();
    captions.on();
    expect(captions.embeddedTrack, _pgs);
  });

  test('a loaded file is known by its name', () {
    SubtitleFormat of(String path) =>
        SubtitleFormat.of(SubtitleTrack.uri(path));
    expect(of('/a/Film.ASS'), SubtitleFormat.styled);
    expect(of('/a/Film.srt'), SubtitleFormat.text);
  });
}
