import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/player/session.dart';
import 'package:sentorr/player/stream/torrent_playback.dart';
import 'package:sentorr/settings/models.dart';
import 'package:sentorr/ui/pages/player/end_screen.dart';
import 'package:sentorr/ui/pages/player/player_ui.dart';
import 'package:sentorr/ui/shared/player_view.dart';

import '../support/tv.dart';
import 'player_tv_support.dart';

const _byHand = AppSettings(skip: SkipSettings(autoSkipIntro: false));

void main() {
  setUpAll(loadTvFonts);

  group('Skip intro', () {
    Future<void> watching(TvPlayer player) async {
      await player.open(settings: _byHand);
      await player.watch();
    }

    playerTest('takes focus once seen, and Select skips', (
      tester,
      player,
    ) async {
      await watching(player);
      await player.intro(590, 660);
      await tester.pump(const Duration(milliseconds: 400));
      expect(player.onPicture, isTrue);
      await player.wait(const Duration(seconds: 1));
      expect(focusedLabel(), contains('Skip intro'));
      expectFocusVisible();
      await press(tester, Remote.select);
      expect(player.engine.seeks, [const Duration(seconds: 660)]);
      expect(player.playback.state.playing, isTrue);
      expect(player.onPicture, isTrue);
    });

    playerTest('a press as it appears still pauses', (tester, player) async {
      await watching(player);
      await player.intro(590, 660);
      await tester.pump(const Duration(milliseconds: 300));
      await press(tester, Remote.select);
      expect(player.engine.seeks, isEmpty);
      expect(player.playback.state.playing, isFalse);
      expect(focusedLabel(), contains('Play'));
      await player.wait(const Duration(seconds: 3));
      expect(focusedLabel(), contains('Play'));
    });

    playerTest('leaves a scrub, a control and a panel alone', (
      tester,
      player,
    ) async {
      await watching(player);
      await player.intro(590, 660);
      await tester.sendKeyEvent(Remote.right);
      await tester.pump(const Duration(milliseconds: 700));
      await tester.sendKeyEvent(Remote.left);
      await tester.pump(const Duration(milliseconds: 700));
      expect(player.onSeekBar, isTrue);
      await player.back();
      player.ui.toggle(PlayerPanel.settings);
      await player.wait(const Duration(seconds: 2));
      expect(focusedLabel(), isNot(contains('Skip')));
      expect(player.ui.panel, PlayerPanel.settings);
    });

    playerTest('Back waves it away before leaving', (tester, player) async {
      await watching(player);
      await player.intro(590, 660);
      await player.wait(const Duration(seconds: 1));
      await player.back();
      expect(player.view, PlayerView.full);
      expect(player.onPicture, isTrue);
      expect(player.engine.seeks, isEmpty);
      await player.wait(const Duration(seconds: 2));
      expect(player.onPicture, isTrue);
    });

    playerTest('gives focus back as it goes, and Left still scrubs', (
      tester,
      player,
    ) async {
      await watching(player);
      await player.intro(590, 660);
      await player.wait(const Duration(seconds: 1));
      player.playback.moveTo(const Duration(seconds: 700));
      await settleTv(tester);
      expect(player.onPicture, isTrue);
      player.playback.moveTo(const Duration(seconds: 600));
      await settleTv(tester);
      await player.wait(const Duration(seconds: 1));
      expect(focusedLabel(), contains('Skip intro'));
      await tester.sendKeyEvent(Remote.left);
      await tester.pump(const Duration(milliseconds: 100));
      expect(player.onSeekBar, isTrue);
      await player.wait(const Duration(seconds: 1));
      expect(player.engine.seeks, [const Duration(seconds: 590)]);
    });
  });

  playerTest('Up next takes focus, and Back dismisses it', (
    tester,
    player,
  ) async {
    await player.open(settings: const AppSettings());
    await player.watch();
    player.playback.moveTo(const Duration(minutes: 59, seconds: 40));
    await player.wait(const Duration(seconds: 1));
    await player.wait(const Duration(seconds: 1));
    expect(focusedLabel(), contains('Play now'));
    expectFocusVisible();
    await player.back();
    expect(player.ui.upNextDismissed, isTrue);
    expect(player.view, PlayerView.full);
    expect(player.onPicture, isTrue);
  });

  group('panels', () {
    for (final page in PlayerSettingsPage.values) {
      playerTest('settings ${page.name} can be walked', (tester, player) async {
        await player.openAndWatch();
        if (page == PlayerSettingsPage.root) {
          player.ui.toggle(PlayerPanel.settings);
        } else {
          player.ui.openSettings(page);
        }
        await settleTv(tester);
        // Shortcuts go from labels, but nothing that only looks like one.
        expect(find.textContaining(RegExp(r'\([A-Z]\)$')), findsNothing);
        if (page == PlayerSettingsPage.compatibility) {
          expect(find.text('Auto (GPU)'), findsOneWidget);
        }
        await expectRemoteReachesAll(tester);
        expect(player.engine.seeks, isEmpty);
        await player.back();
        for (var up = page.parent; up != null; up = up.parent) {
          expect(player.ui.settingsPage, up);
          expectFocusVisible();
          await player.back();
        }
        expect(player.ui.panel, PlayerPanel.none);
        expect(focusedLabel(), contains('Settings'));
      });
    }

    playerTest('the episodes can be walked', (tester, player) async {
      await player.openAndWatch();
      player.ui.toggle(PlayerPanel.queue);
      await settleTv(tester);
      expect(focusedLabel(), contains('Episode 1'));
      await expectRemoteReachesAll(tester);
      await player.back();
      expect(focusedLabel(), contains('queue'));
    });

    playerTest('the torrents can be walked', (tester, player) async {
      await player.openAndWatch();
      player.ui.toggle(PlayerPanel.torrents);
      await settleTv(tester);
      expectFocusVisible();
      await expectRemoteReachesAll(tester);
      await player.back();
      expect(focusedLabel(), contains('orrent'));
    });
  });

  playerTest('a settings page opens on the choice in use', (
    tester,
    player,
  ) async {
    await player.openAndWatch();
    player.ui.toggle(PlayerPanel.settings);
    await settleTv(tester);
    expect(focusedLabel(), 'Subtitles, None');
    await press(tester, Remote.down, times: 3);
    expect(focusedLabel(), 'Playback speed, Normal');
    await press(tester, Remote.select);
    expect(focusedLabel(), 'Normal');
    await press(tester, Remote.down);
    await press(tester, Remote.select);
    expect(player.playback.state.rate, 1.25);
    await player.back();
    expect(focusedLabel(), startsWith('Playback speed'));
    await press(tester, Remote.up, times: 2);
    await press(tester, Remote.select);
    expect(player.ui.settingsPage, PlayerSettingsPage.audio);
    player.ui.openSettings(PlayerSettingsPage.volume);
    await settleTv(tester);
    expect(focusedLabel(), '100%');
    await player.back();
    expect(focusedLabel(), startsWith('Volume'));
  });

  group('the end', () {
    Future<void> end(WidgetTester tester, TvPlayer player) async {
      await player.open(items: 1);
      await player.watch();
      player.playback.complete();
      await settleTv(tester);
      expect(find.byType(EndScreen), findsOneWidget);
    }

    playerTest('focuses what to do next, all in reach', (tester, player) async {
      await end(tester, player);
      expectFocusVisible();
      await expectRemoteReachesAll(tester);
      expect(player.engine.seeks, isEmpty);
    });

    playerTest('Left scrubs back from it only with a media key', (
      tester,
      player,
    ) async {
      await end(tester, player);
      player.playback.moveTo(const Duration(hours: 1));
      await tester.sendKeyEvent(LogicalKeyboardKey.mediaRewind);
      await tester.pump();
      await tester.pump();
      expect(player.ui.covered, isFalse);
      expect(player.onSeekBar, isTrue);
      await player.back();
      await settleTv(tester);
      expect(player.ui.covered, isTrue);
      expectFocusVisible();
      expect(player.engine.seeks, isEmpty);
    });

    playerTest('Back closes the player', (tester, player) async {
      await end(tester, player);
      await player.back();
      expect(player.container.read(playerSessionProvider), isNull);
    });
  });

  group('trouble', () {
    playerTest('a failed stream offers a way on at once', (
      tester,
      player,
    ) async {
      await player.openAndWatch();
      player.stage(StreamStage.failed);
      await settleTv(tester);
      expectFocusVisible();
      expect(player.onPicture, isFalse);
      await expectRemoteReachesAll(tester);
      await player.back();
      expect(player.container.read(playerSessionProvider), isNull);
    });

    playerTest('a queue that cannot load can be retried', (
      tester,
      player,
    ) async {
      await player.openAndWatch();
      await player.failQueue();
      expectFocusVisible();
      expect(focusedLabel(), 'Try again');
      await expectRemoteReachesAll(tester);
    });

    playerTest('a pending switch is answered and gives focus back', (
      tester,
      player,
    ) async {
      await player.openAndWatch();
      player.stage(StreamStage.switching);
      await settleTv(tester);
      expectFocusVisible();
      expect(player.onPicture, isFalse);
      await expectRemoteReachesAll(tester);
      player.stage(StreamStage.streaming);
      await settleTv(tester);
      expect(player.ui.covered, isFalse);
      expect(player.onPicture, isTrue);
    });

    playerTest('Back while it loads leaves the player', (tester, player) async {
      await player.open(stage: StreamStage.finding, duration: Duration.zero);
      expect(player.onPicture || focusedLabel() != null, isTrue);
      await press(tester, Remote.down);
      expectFocusVisible();
      await player.back();
      expect(player.container.read(playerSessionProvider), isNull);
    });
  });

  playerTest('stats close with Back', (tester, player) async {
    await player.openAndWatch();
    player.ui.toggleStats();
    await settleTv(tester);
    await press(tester, Remote.select); // Paused, the controls stay up.
    // Up past the seek bar and the readout to its buttons, and across them.
    await press(tester, Remote.up, times: 3);
    final lefts = <double>{};
    for (var i = 0; i < 4; i++) {
      expectFocusVisible();
      lefts.add(FocusManager.instance.primaryFocus!.rect.left);
      await press(tester, Remote.right);
    }
    expect(lefts, hasLength(4));
    // A panel keeps focus from wandering into them.
    player.ui.toggle(PlayerPanel.settings);
    await settleTv(tester);
    await press(tester, Remote.left, times: 2);
    expect(focusedLabel(), startsWith('Subtitles'));
    await player.back();
    await player.back();
    expect(player.ui.statsVisible, isFalse);
    expect(player.view, PlayerView.full);
  });

  group('docked', () {
    playerTest('Right past the end reaches it, Left comes back', (
      tester,
      player,
    ) async {
      await player.openAndWatch();
      player.container.read(playerViewProvider.notifier).minimize();
      await settleTv(tester);
      expect(player.view, PlayerView.mini);
      expect(focusedLabel(), 'One');
      await press(tester, Remote.right);
      expect(focusedLabel(), contains('xpand'));
      expectFocusVisible();
      await press(tester, Remote.left);
      expect(focusedLabel(), 'One');
      await press(tester, Remote.right);
      await press(tester, Remote.select);
      expect(player.view, PlayerView.full);
      expect(player.onPicture, isTrue);
    });

    playerTest('media keys still work', (tester, player) async {
      await player.openAndWatch();
      player.container.read(playerViewProvider.notifier).minimize();
      await settleTv(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.mediaPlayPause);
      expect(player.playback.state.playing, isFalse);
      await settleTv(tester);
      expect(focusedLabel(), 'One');
    });
  });

  for (final brightness in [Brightness.dark]) {
    playerTest('controls keep clear of the edges in ${brightness.name}', (
      tester,
      player,
    ) async {
      await player.open(index: 1, brightness: brightness);
      await press(tester, Remote.select);
      const safe = Rect.fromLTRB(48, 27, 912, 513);
      for (final way in [
        ...List.filled(9, Remote.right),
        Remote.up,
        Remote.up,
        Remote.left,
        Remote.left,
        Remote.left,
      ]) {
        await press(tester, way);
        final node = FocusManager.instance.primaryFocus!;
        expect(
          safe.inflate(1).expandToInclude(node.rect),
          safe.inflate(1),
          reason: focusedLabel(),
        );
      }
    });
  }
}
