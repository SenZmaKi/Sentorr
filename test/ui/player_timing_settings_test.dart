import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/player/stream/torrent_playback.dart';
import 'package:sentorr/ui/pages/player/menu_rows.dart';
import 'package:sentorr/ui/pages/player/player_ui.dart';

import '../support/tv.dart';
import 'player_tv_support.dart';

/// Goes up or down to the step row, then right to [label] on it.
Future<void> _reach(WidgetTester tester, String label) async {
  for (var i = 0; i < 12; i++) {
    final row = tester.getCenter(find.byTooltip(label)).dy;
    final at = FocusManager.instance.primaryFocus!.rect.center.dy;
    if ((at - row).abs() < 4) break;
    await press(tester, at < row ? Remote.down : Remote.up);
  }
  for (var i = 0; i < 3 && focusedLabel() != label; i++) {
    await press(tester, Remote.right);
  }
  expect(focusedLabel(), label);
}

void main() {
  setUpAll(loadTvFonts);

  Iterable<String> ticked(WidgetTester tester) => tester
      .widgetList<PlayerMenuRow>(find.byType(PlayerMenuRow))
      .where((row) => row.selected == true)
      .map((row) => row.label);

  playerTest('speed moves finely, and pressing the amount resets it', (
    tester,
    player,
  ) async {
    await player.openAndWatch();
    player.ui.openSettings(PlayerSettingsPage.speed);
    await settleTv(tester);
    expect(focusedLabel(), 'Normal');
    expect(ticked(tester), ['Normal']);
    await _reach(tester, 'Faster by 0.05×');
    await press(tester, Remote.select, times: 3);
    expect(player.playback.state.rate, 1.15);
    expect(find.text('1.15×'), findsWidgets);
    expect(ticked(tester), isEmpty);
    expect(focusedLabel(), 'Faster by 0.05×');
    await press(tester, Remote.left, times: 2);
    expect(focusedLabel(), 'Slower by 0.05×');
    await press(tester, Remote.select);
    expect(player.playback.state.rate, 1.1);
    await press(tester, Remote.right);
    expect(focusedLabel(), '1.10×');
    await press(tester, Remote.select);
    expect(player.playback.state.rate, 1);
    expect(ticked(tester), ['Normal']);
  });

  playerTest('a remote starts on a speed between presets', (
    tester,
    player,
  ) async {
    player.playback.state = player.playback.state.copyWith(rate: 1.05);
    await player.openAndWatch();
    player.ui.openSettings(PlayerSettingsPage.speed);
    await settleTv(tester);
    expect(focusedLabel(), '1.05×');
    expectFocusVisible();
    await expectRemoteReachesAll(tester);
  });

  playerTest('the speed keys go to the nearest preset', (tester, player) async {
    player.playback.state = player.playback.state.copyWith(rate: 1.1);
    await player.openAndWatch();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.period);
    expect(player.playback.state.rate, 1.25);
    player.playback.state = player.playback.state.copyWith(rate: 1.1);
    await tester.sendKeyEvent(LogicalKeyboardKey.comma);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    expect(player.playback.state.rate, 1);
  });

  playerTest('a delay says it is remembered once there is one', (
    tester,
    player,
  ) async {
    await player.openAndWatch();
    player.engine.streaming.status.value = const StreamStatus(
      stage: StreamStage.streaming,
      fileKey: 'a:0',
    );
    player.ui.openSettings(PlayerSettingsPage.audioOptions);
    await settleTv(tester);
    expect(find.text('Remembered for this file.'), findsNothing);
    await _reach(tester, 'Audio delay: 0.1 s later');
    await press(tester, Remote.select);
    expect(find.text('Remembered for this file.'), findsOneWidget);
    expect(
      player.engine.delays['a:0']!.audio,
      const Duration(milliseconds: 100),
    );
    await expectRemoteReachesAll(tester);
  });
}
