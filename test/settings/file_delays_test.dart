import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/settings/file_delays.dart';
import 'package:sentorr/settings/playback_preferences.dart';

void main() {
  const late = FileDelays(
    audio: Duration(milliseconds: 300),
    subtitles: Duration(milliseconds: -1200),
  );

  PlaybackPreferences reload(PlaybackPreferences p) =>
      PlaybackPreferences.fromJson(jsonDecode(jsonEncode(p.toJson())));

  test('delays and in-between speeds survive the settings file', () {
    final saved = const PlaybackPreferences(speed: 1.05)
        .withDelays('a:0', late);
    expect(reload(saved).delays, {'a:0': late});
    expect(reload(saved).speed, 1.05);
  });

  test('settings from before delays still load', () {
    final old = const PlaybackPreferences(volume: 80).toJson()
      ..remove('delays');
    final loaded = PlaybackPreferences.fromJson(old);
    expect(loaded.volume, 80);
    expect(loaded.delays, isEmpty);
  });

  test('unreadable delays are none, without losing the others', () {
    final loaded = PlaybackPreferences.fromJson({
      'delays': {
        'a:0': late.toJson(),
        'b:0': 'soon',
        'c:0': {'audio': 'x', 'subtitles': null},
        'd:0': {'audio': 60001, 'subtitles': 200},
        'e:0': {'audio': double.nan},
      },
    });
    expect(loaded.delays, {
      'a:0': late,
      'd:0': const FileDelays(subtitles: Duration(milliseconds: 200)),
    });
    expect(PlaybackPreferences.fromJson({'delays': 3}).delays, isEmpty);
  });

  test('a file back in step is forgotten, and the oldest make room', () {
    var p = const PlaybackPreferences().withDelays('a:0', late);
    expect(p.withDelays('a:0', const FileDelays()).delays, isEmpty);
    p = p.withDelays('b:0', late);
    for (var i = 0; i < FileDelays.maxFiles - 1; i++) {
      if (i == 5) p = p.withDelays('a:0', late);
      p = p.withDelays('n:$i', late);
    }
    expect(p.delays, hasLength(FileDelays.maxFiles));
    expect(p.delays, contains('a:0'));
    expect(p.delays, isNot(contains('b:0')));
  });
}
