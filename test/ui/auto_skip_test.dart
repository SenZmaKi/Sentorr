import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/settings/models.dart';
import 'package:sentorr/skip/models.dart';

import '../support/tv.dart';
import 'player_tv_support.dart';

const _kinds = {
  SegmentKind.intro: SkipSettings(autoSkipIntro: true),
  SegmentKind.recap: SkipSettings(autoSkipIntro: false, autoSkipRecap: true),
  SegmentKind.credits: SkipSettings(
    autoSkipIntro: false,
    autoSkipCredits: true,
  ),
};

void main() {
  setUpAll(loadTvFonts);

  for (final MapEntry(key: on, value: skip) in _kinds.entries) {
    for (final kind in _kinds.keys) {
      playerTest('with only ${on.name} on, ${kind.name}', (
        tester,
        player,
      ) async {
        await player.open(settings: AppSettings(skip: skip));
        await player.watch();
        await player.segment(kind, 590, 660);
        await player.wait(const Duration(seconds: 4));
        expect(
          player.engine.seeks,
          kind == on ? [const Duration(seconds: 660)] : isEmpty,
        );
      });
    }
  }

  playerTest('credits chosen to watch keep playing, and can be skipped', (
    tester,
    player,
  ) async {
    await player.open(
      settings: const AppSettings(skip: SkipSettings(autoSkipCredits: true)),
    );
    await player.watch();
    await player.segment(SegmentKind.credits, 590, 660);
    await player.wait(const Duration(seconds: 1));
    await press(tester, Remote.right);
    await press(tester, Remote.select);
    await player.wait(const Duration(seconds: 4));
    expect(player.engine.seeks, isEmpty);
    expect(player.onPicture, isTrue);
    await tester.tap(find.text('Skip credits'));
    await tester.pump();
    expect(player.engine.seeks, [const Duration(seconds: 660)]);
  });
}
