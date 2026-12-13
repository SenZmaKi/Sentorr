import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/settings/models.dart';

void main() {
  test('defaults trust file chapters first and auto-skip after 3 s', () {
    final s = SkipSettings.fromJson({});
    expect(s.sources, [
      SkipSource.chapters,
      SkipSource.audio,
      SkipSource.video,
      SkipSource.introDb,
      SkipSource.theIntroDb,
    ]);
    expect(s.autoSkipIntro, isTrue);
    expect(s.autoPlayNext, isTrue);
    expect(s.autoSkipDelaySeconds, 3);
  });

  test('order and switches survive a round trip', () {
    final s = const SkipSettings()
        .copyWith(
          order: [
            SkipSource.theIntroDb,
            SkipSource.introDb,
            SkipSource.audio,
            SkipSource.video,
            SkipSource.chapters,
          ],
          autoSkipDelaySeconds: 7,
        )
        .toggled(SkipSource.video, false);
    final read = SkipSettings.fromJson(s.toJson());
    expect(read.order, [
      SkipSource.theIntroDb,
      SkipSource.introDb,
      SkipSource.audio,
      SkipSource.video,
      SkipSource.chapters,
    ]);
    expect(read.sources, [
      SkipSource.theIntroDb,
      SkipSource.introDb,
      SkipSource.audio,
      SkipSource.chapters,
    ]);
    expect(read.autoSkipDelaySeconds, 7);
    expect(read.toggled(SkipSource.video, true).sources, read.order);
  });

  test('a saved order keeps working when sources change', () {
    final s = SkipSettings.fromJson({
      'order': ['introDb', 'removed', 'introDb'],
      'disabled': ['unknown'],
      'autoSkipDelaySeconds': 99,
    });
    // Missing sources return to their default places.
    expect(s.order, [
      SkipSource.chapters,
      SkipSource.audio,
      SkipSource.video,
      SkipSource.introDb,
      SkipSource.theIntroDb,
    ]);
    expect(s.disabled, isEmpty);
    expect(s.autoSkipDelaySeconds, 3);
  });

  test('an order saved before file chapters existed puts them first', () {
    final s = SkipSettings.fromJson({
      'order': ['introDb', 'audio', 'video'],
    });
    expect(s.order, [
      SkipSource.chapters,
      SkipSource.introDb,
      SkipSource.audio,
      SkipSource.video,
      SkipSource.theIntroDb,
    ]);
  });

  test('app settings carry skip settings', () {
    final app = const AppSettings().copyWith(
      skip: const SkipSettings(autoPlayNext: false),
    );
    expect(AppSettings.fromJson(app.toJson()).skip.autoPlayNext, isFalse);
  });
}
