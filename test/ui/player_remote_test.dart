import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/player/session.dart';
import 'package:sentorr/shared/android_tv.dart';
import 'package:sentorr/ui/pages/player/player_ui.dart';
import 'package:sentorr/ui/shared/player_view.dart';

import '../support/tv.dart';
import 'player_tv_support.dart';

const _start = Duration(minutes: 10);

void main() {
  group('scrubbing', () {
    playerTest('the bare picture shows where it leads and seeks once', (
      tester,
      player,
    ) async {
      await player.openAndWatch();
      await tester.sendKeyEvent(Remote.right);
      await tester.sendKeyEvent(Remote.right);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump();
      expect(player.onSeekBar, isTrue);
      expect(player.ui.controlsVisible, isTrue);
      expect(player.engine.seeks, isEmpty);
      expect(find.text('10:20'), findsWidgets);
      await player.wait(const Duration(seconds: 1));
      expect(player.engine.seeks, [const Duration(minutes: 10, seconds: 20)]);
      await player.wait(const Duration(seconds: 5));
      expect(player.ui.controlsVisible, isFalse);
      expect(player.onPicture, isTrue);
    });

    playerTest('a held key is one seek however long it repeats', (
      tester,
      player,
    ) async {
      await player.openAndWatch();
      await tester.sendKeyDownEvent(Remote.right);
      await tester.pump(const Duration(milliseconds: 500));
      for (var i = 0; i < 100; i++) {
        await tester.sendKeyRepeatEvent(Remote.right);
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.sendKeyUpEvent(Remote.right);
      expect(player.engine.seeks, isEmpty);
      await player.wait(const Duration(seconds: 1));
      expect(player.engine.seeks, hasLength(1));
      expect(player.engine.seeks.single, greaterThan(_start * 1.5));
    });

    playerTest('Select seeks at once and does not pause', (
      tester,
      player,
    ) async {
      await player.openAndWatch();
      await tester.sendKeyEvent(Remote.left);
      await tester.pump();
      await tester.sendKeyEvent(Remote.select);
      expect(player.engine.seeks, [_start - const Duration(seconds: 10)]);
      expect(player.playback.state.playing, isTrue);
      await player.wait(const Duration(seconds: 2));
      expect(player.engine.seeks, hasLength(1));
    });

    playerTest('Back cancels only the scrub, by pop or by Escape', (
      tester,
      player,
    ) async {
      await player.openAndWatch();
      await tester.sendKeyEvent(Remote.right);
      await tester.pump();
      await player.back();
      expect(player.view, PlayerView.full);
      expect(player.ui.controlsVisible, isFalse);
      expect(player.onPicture, isTrue);
      await tester.sendKeyEvent(Remote.right);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await player.wait(const Duration(seconds: 2));
      expect(player.view, PlayerView.full);
      expect(player.onPicture, isTrue);
      expect(player.engine.seeks, isEmpty);
    });

    playerTest('from the controls it returns to the controls', (
      tester,
      player,
    ) async {
      await player.openAndWatch();
      await press(tester, Remote.down);
      await press(tester, Remote.up);
      expect(player.onSeekBar, isTrue);
      await tester.sendKeyEvent(Remote.right);
      await tester.pump();
      await player.back();
      expect(player.ui.controlsVisible, isTrue);
      expect(player.onSeekBar, isTrue);
      expect(player.engine.seeks, isEmpty);
    });

    playerTest('with no length yet the controls show instead', (
      tester,
      player,
    ) async {
      await player.open(duration: Duration.zero);
      await tester.sendKeyEvent(Remote.right);
      await settleTv(tester);
      expect(player.engine.seeks, isEmpty);
      expect(focusedLabel(), contains('Pause'));
    });
  });

  group('controls', () {
    playerTest('Select pauses and shows them, then acts on Play', (
      tester,
      player,
    ) async {
      await player.openAndWatch();
      await press(tester, Remote.select);
      expect(player.playback.state.playing, isFalse);
      expect(player.ui.controlsVisible, isTrue);
      expect(focusedLabel(), contains('Play'));
      await press(tester, Remote.select);
      expect(player.playback.state.playing, isTrue);
    });

    for (final key in [Remote.up, Remote.down]) {
      playerTest('${key.keyLabel} shows them on Play', (tester, player) async {
        await player.openAndWatch();
        await press(tester, key);
        expect(player.ui.controlsVisible, isTrue);
        expect(focusedLabel(), contains('Pause'));
        expect(player.playback.state.playing, isTrue);
      });
    }

    playerTest('every one is in reach', (tester, player) async {
      await player.open(index: 1);
      await press(tester, Remote.select); // Paused, they stay up.
      expect(player.playback.state.playing, isFalse);
      expect(find.byTooltip('Pop out (Shift+P)'), findsNothing);
      // From Play: up to the seek bar and the top bar, and back.
      await press(tester, Remote.up);
      expect(player.onSeekBar, isTrue);
      await press(tester, Remote.up);
      expect(player.onSeekBar, isFalse);
      expectFocusVisible();
      await press(tester, Remote.down);
      expect(player.onSeekBar, isTrue);
      await press(tester, Remote.down);
      final seen = <String?>{};
      for (var i = 0; i < 12; i++) {
        await press(tester, Remote.left);
      }
      for (var i = 0; i < 14; i++) {
        seen.add(focusedLabel());
        expectFocusVisible();
        await press(tester, Remote.right);
      }
      expect(
        seen.join('|'),
        allOf(
          contains('Restart'),
          contains('Play'),
          contains('Next'),
          contains('Settings'),
          contains('orrent'),
        ),
      );
    });

    playerTest('they stay while navigated and leave when idle', (
      tester,
      player,
    ) async {
      await player.openAndWatch();
      await press(tester, Remote.down);
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(seconds: 4));
        await press(tester, i.isEven ? Remote.right : Remote.left);
        expect(player.ui.controlsVisible, isTrue);
      }
      await player.wait(const Duration(seconds: 6));
      expect(player.ui.controlsVisible, isFalse);
      expect(player.onPicture, isTrue);
    });

    playerTest('they come back where they were left', (tester, player) async {
      await player.openAndWatch();
      await press(tester, Remote.down);
      for (var i = 0; i < 10; i++) {
        if (focusedLabel()?.contains('orrents') ?? false) break;
        await press(tester, Remote.right);
      }
      expect(focusedLabel(), contains('orrents'));
      await player.watch();
      await press(tester, Remote.down);
      expect(focusedLabel(), contains('orrents'));
      // Select acts on the picture, so its answer is Play.
      await player.watch();
      await press(tester, Remote.select);
      expect(focusedLabel(), contains('Play'));
      await press(tester, Remote.select);
      // Another video starts over.
      await tester.sendKeyEvent(LogicalKeyboardKey.mediaTrackNext);
      await settleTv(tester);
      await player.watch();
      await press(tester, Remote.down);
      expect(focusedLabel(), contains('Pause'));
    });

    playerTest('further Down does not open what is only recommended', (
      tester,
      player,
    ) async {
      await player.open(kind: QueueKind.recommendations);
      await player.watch();
      await press(tester, Remote.down, times: 2);
      expect(player.ui.panel, PlayerPanel.none);
      expect(focusedLabel(), contains('Pause'));
    });

    playerTest('leaving the app stops the sound until the viewer is back', (
      tester,
      player,
    ) async {
      isAndroidTv = true;
      addTearDown(() => isAndroidTv = false);
      await player.openAndWatch();
      void become(List<AppLifecycleState> states) =>
          states.forEach(tester.binding.handleAppLifecycleStateChanged);
      become([
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
      ]);
      await tester.pump();
      await tester.pump();
      expect(player.playback.state.playing, isFalse);
      become([
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]);
      await settleTv(tester);
      expect(player.playback.state.playing, isTrue);
    });

    playerTest('further Down opens the episodes on the one playing', (
      tester,
      player,
    ) async {
      await player.open(index: 1);
      await player.watch();
      await press(tester, Remote.down);
      await press(tester, Remote.down);
      expect(player.ui.panel, PlayerPanel.queue);
      expect(focusedLabel(), contains('Episode 2'));
      await press(tester, Remote.down);
      expect(focusedLabel(), contains('Episode 3'));
      await press(tester, Remote.select);
      expect(player.session!.current!.name, 'Episode 3');
      expect(player.ui.panel, PlayerPanel.none);
      expect(player.onPicture, isTrue);
    });
  });

  group('Back', () {
    playerTest('goes one step at a time and closes last', (
      tester,
      player,
    ) async {
      await player.openAndWatch();
      await press(tester, Remote.down);
      player.ui.openSettings(PlayerSettingsPage.speed);
      await settleTv(tester);
      expect(focusedLabel(), contains('Normal'));
      await player.back();
      expect(player.ui.settingsPage, PlayerSettingsPage.root);
      expect(player.ui.panel, PlayerPanel.settings);
      expect(focusedLabel(), contains('speed'));
      await player.back();
      expect(player.ui.panel, PlayerPanel.none);
      expect(player.ui.controlsVisible, isTrue);
      expect(focusedLabel(), contains('Settings'));
      await player.back();
      expect(player.ui.controlsVisible, isFalse);
      expect(player.view, PlayerView.full);
      expect(player.onPicture, isTrue);
      await player.back();
      expect(player.container.read(playerSessionProvider), isNull);
    });

    playerTest('hides the controls of a paused picture too', (
      tester,
      player,
    ) async {
      await player.openAndWatch();
      await press(tester, Remote.select);
      await player.back();
      expect(player.view, PlayerView.full);
      expect(player.ui.controlsVisible, isFalse);
      expect(player.playback.state.playing, isFalse);
    });

    playerTest('as a key does not bring the controls back', (
      tester,
      player,
    ) async {
      await player.openAndWatch();
      await tester.sendKeyEvent(
        LogicalKeyboardKey.goBack,
        physicalKey: PhysicalKeyboardKey.escape,
      );
      await player.back();
      expect(player.container.read(playerSessionProvider), isNull);
    });
  });

  group('media keys', () {
    playerTest('play and pause fire once, whatever has focus', (
      tester,
      player,
    ) async {
      await player.openAndWatch();
      await tester.sendKeyEvent(LogicalKeyboardKey.mediaPlayPause);
      expect(player.playback.state.playing, isFalse);
      await tester.sendKeyEvent(LogicalKeyboardKey.mediaPause);
      expect(player.playback.state.playing, isFalse);
      await press(tester, Remote.down);
      await tester.sendKeyEvent(LogicalKeyboardKey.mediaPlay);
      expect(player.playback.state.playing, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.mediaPlay);
      expect(player.playback.state.playing, isTrue);
      await settleTv(tester);
    });

    playerTest('fast forward and rewind scrub', (tester, player) async {
      await player.openAndWatch();
      await tester.sendKeyEvent(LogicalKeyboardKey.mediaFastForward);
      await tester.sendKeyEvent(LogicalKeyboardKey.mediaFastForward);
      await tester.sendKeyEvent(LogicalKeyboardKey.mediaRewind);
      expect(player.engine.seeks, isEmpty);
      await player.wait(const Duration(seconds: 1));
      expect(player.engine.seeks, [_start + const Duration(seconds: 10)]);
    });

    playerTest('next, previous and stop', (tester, player) async {
      await player.openAndWatch();
      await tester.sendKeyEvent(LogicalKeyboardKey.mediaTrackNext);
      await settleTv(tester);
      expect(player.session!.current!.name, 'Episode 2');
      player.playback.moveTo(Duration.zero);
      await tester.sendKeyEvent(LogicalKeyboardKey.mediaTrackPrevious);
      await settleTv(tester);
      expect(player.session!.current!.name, 'Episode 1');
      await tester.sendKeyEvent(LogicalKeyboardKey.mediaStop);
      await settleTv(tester);
      expect(player.container.read(playerSessionProvider), isNull);
    });
  });
}
