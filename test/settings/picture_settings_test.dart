import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/settings/picture_settings.dart';
import 'package:sentorr/settings/playback_preferences.dart';

void main() {
  test('choices survive being saved', () {
    final saved = PlaybackPreferences(
      picture: const PictureSettings(
        size: PictureSize.stretch,
        deinterlacing: Deinterlacing.on,
      ).withTitle('tt1', const TitlePicture(aspect: PictureAspect.scope)),
    );
    final read = PlaybackPreferences.fromJson(
      jsonDecode(jsonEncode(saved.toJson())),
    ).picture;
    expect(read.size, PictureSize.stretch);
    expect(read.deinterlacing, Deinterlacing.on);
    expect(read.titles, {
      'tt1': const TitlePicture(aspect: PictureAspect.scope),
    });
  });

  test('missing and malformed values fall back', () {
    for (final json in [
      null,
      'fill',
      {'size': 3, 'deinterlacing': 'sometimes', 'titles': []},
    ]) {
      final read = PlaybackPreferences.fromJson({
        'volume': 50,
        'picture': json,
      });
      expect(read.volume, 50);
      expect(read.picture.size, PictureSize.fit);
      expect(read.picture.deinterlacing, Deinterlacing.auto);
      expect(read.picture.titles, isEmpty);
    }
    final titles = PictureSettings.fromJson({
      'titles': {
        'a': 'wide',
        'b': {'aspect': '21:9', 'zoom': 500},
        'c': {'aspect': 'fourThree', 'zoom': double.nan},
      },
    }).titles;
    expect(titles, {
      'b': const TitlePicture(),
      'c': const TitlePicture(aspect: PictureAspect.fourThree),
    });
  });

  test('remembers the latest titles, and only those with a choice', () {
    var settings = const PictureSettings();
    for (var i = 0; i <= PictureSettings.maxTitles; i++) {
      settings = settings.withTitle('$i', const TitlePicture(zoom: 105));
    }
    expect(settings.titles, hasLength(PictureSettings.maxTitles));
    expect(settings.titles, isNot(contains('0')));
    settings = settings.withTitle('5', const TitlePicture());
    expect(settings.titles, isNot(contains('5')));
  });
}
