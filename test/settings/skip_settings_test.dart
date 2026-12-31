import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/settings/models.dart';

void main() {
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
}
