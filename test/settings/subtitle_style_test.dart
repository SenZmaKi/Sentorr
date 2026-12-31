import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/player/handoff_settings.dart';
import 'package:sentorr/settings/models.dart';
import 'package:sentorr/settings/playback_preferences.dart';

void main() {
  test('older settings get the usual look, and a chosen one persists', () {
    expect(StreamingSettings.fromJson({}).subtitleStyle, const SubtitleStyle());
    const style = SubtitleStyle(
      scale: 150,
      position: 80,
      background: SubtitleBackground.outline,
    );
    final saved = const StreamingSettings()
        .copyWith(subtitleStyle: style)
        .copyWith(captionsEnabled: true);
    expect(StreamingSettings.fromJson(saved.toJson()).subtitleStyle, style);
  });

  test('malformed and out-of-range values fall back one by one', () {
    for (final value in [null, 3, 'big', <Object>[], <String, dynamic>{}]) {
      expect(SubtitleStyle.fromJson(value), const SubtitleStyle());
    }
    expect(
      SubtitleStyle.fromJson(const {
        'scale': 900,
        'position': 'top',
        'background': 'none',
      }),
      const SubtitleStyle(background: SubtitleBackground.none),
    );
    expect(
      SubtitleStyle.fromJson(const {
        'scale': 120,
        'position': 0,
        'background': 7,
      }),
      const SubtitleStyle(scale: 120),
    );
  });

  test('steps stop at the ends of each range', () {
    var style = const SubtitleStyle();
    expect(style.resized(1).scale, 110);
    expect(style.resized(-20).scale, 50);
    expect(style.resized(20).scale, 200);
    expect(style.raisedBy(1).raised, 5);
    expect(style.raisedBy(-1), style);
    style = style.raisedBy(40);
    expect(style.raised, 50);
    expect(style.raisedBy(-40).position, SubtitleStyle.lowest);
  });

  test('a loaded file is remembered here but never crosses a handoff', () {
    const choice = TrackPreference(
      '-1',
      'Film.en',
      null,
      file: true,
      path: '/here/Film.en.srt',
    );
    expect(TrackPreference.fromJson(choice.toJson())!.path, choice.path);
    expect(
      TrackPreference.fromJson({...choice.toJson(), 'path': 4})!.path,
      isNull,
    );
    final sent = const HandoffSettings(
      volume: 100,
      speed: 1,
      item: ItemPlaybackPreferences(subtitle: choice, captionsEnabled: true),
    ).toJson();
    final received = HandoffSettings.decode(sent)!.item.subtitle!;
    expect(received.title, 'Film.en');
    expect(received.path, isNull);
  });
}
