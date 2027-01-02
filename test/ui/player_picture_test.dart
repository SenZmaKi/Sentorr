import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/settings/picture_settings.dart';
import 'package:sentorr/settings/video_compatibility.dart';
import 'package:sentorr/ui/pages/player/picture_view.dart';
import 'package:sentorr/ui/pages/player/local_actions.dart';
import 'package:sentorr/ui/pages/player/player_actions.dart';
import 'package:sentorr/ui/pages/player/player_input.dart';
import 'package:sentorr/ui/pages/player/stage_gestures.dart';
import 'package:sentorr/ui/pages/player/player_ui.dart';
import 'package:sentorr/ui/shared/player_view.dart';

import '../support/tv.dart';
import 'player_tv_support.dart';

class _Actions implements PlayerActions {
  @override
  final ui = PlayerUi();
  final done = <Object>[];

  @override
  late final local = _Local(done);
  @override
  void seekBy(Duration delta) => done.add(delta.inSeconds);
  @override
  void togglePlay({bool acknowledge = true}) => done.add('play');
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Local implements LocalPlayerActions {
  _Local(this.done);
  final List<Object> done;

  @override
  void setPictureSize(PictureSize size) => done.add(size);
  @override
  void cyclePictureSize() => done.add('cycle');
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  setUpAll(loadTvFonts);

  group('the picture', () {
    /// The size of the picture in a 640×360 room.
    Future<Size> shown(
      WidgetTester tester, {
      Size? video = const Size(1440, 1080),
      PictureSize size = PictureSize.fit,
      double? aspect,
      double zoom = 1,
    }) async {
      await tester.pumpWidget(
        Center(
          child: SizedBox(
            width: 640,
            height: 360,
            child: PictureFrame(
              video: video,
              size: size,
              aspect: aspect,
              zoom: zoom,
              child: const SizedBox(key: ValueKey('picture')),
            ),
          ),
        ),
      );
      final picture = find.byKey(const ValueKey('picture'));
      final room = tester.getRect(find.byType(PictureFrame));
      expect(room.size, const Size(640, 360));
      expect(tester.getCenter(picture), room.center);
      // Whatever its size, it never paints outside the room.
      expect(tester.getRect(find.byType(ClipRect)), room);
      return tester.getSize(picture);
    }

    testWidgets('fits, fills or stretches', (tester) async {
      expect(await shown(tester), const Size(480, 360));
      expect(await shown(tester, size: PictureSize.fill), const Size(640, 480));
      expect(
        await shown(tester, size: PictureSize.stretch),
        const Size(640, 360),
      );
      const wide = Size(1920, 960);
      expect(await shown(tester, video: wide), const Size(640, 320));
      expect(
        await shown(tester, video: wide, size: PictureSize.fill),
        const Size(720, 360),
      );
      expect(await shown(tester, video: null), const Size(640, 360));
    });

    testWidgets('takes another shape and back, and zooms', (tester) async {
      expect(await shown(tester, aspect: 2), const Size(640, 320));
      expect(await shown(tester), const Size(480, 360));
      expect(await shown(tester, zoom: 1.5), const Size(720, 540));
    });
  });

  group('on the stage', () {
    Future<_Actions> pump(WidgetTester tester) async {
      final actions = _Actions();
      await tester.pumpWidget(
        MaterialApp(
          home: PlayerUiScope(
            ui: actions.ui,
            child: StageGestures(actions: actions, child: const SizedBox()),
          ),
        ),
      );
      addTearDown(actions.ui.dispose);
      return actions;
    }

    Future<void> pinch(WidgetTester tester, double from, double to) async {
      const centre = Offset(400, 300);
      final a = await tester.startGesture(centre - Offset(from, 0));
      final b = await tester.startGesture(centre + Offset(from, 0));
      for (var i = 1; i <= 10; i++) {
        final at = Offset(from + (to - from) * i / 10, 0);
        await a.moveTo(centre - at);
        await b.moveTo(centre + at);
      }
      await a.up();
      await b.up();
      await tester.pump(const Duration(milliseconds: 400));
    }

    testWidgets('a pinch fills or fits once, and is no tap', (tester) async {
      final actions = await pump(tester);
      await pinch(tester, 50, 200);
      expect(actions.done, [PictureSize.fill]);
      await pinch(tester, 200, 50);
      expect(actions.done, [PictureSize.fill, PictureSize.fit]);
    });

    testWidgets('a tap plays, a drag does nothing', (tester) async {
      final actions = await pump(tester);
      await tester.dragFrom(const Offset(300, 300), const Offset(200, 0));
      await tester.pump(const Duration(milliseconds: 400));
      expect(actions.done, isEmpty);
      await tester.tapAt(const Offset(600, 300));
      await tester.pump(const Duration(milliseconds: 400));
      expect(actions.done, ['play']);
      actions.ui.toggle(PlayerPanel.settings);
      await tester.tapAt(const Offset(100, 300));
      await tester.pump(const Duration(milliseconds: 400));
      // Beside an open panel it only closes that.
      expect(actions.ui.panel, PlayerPanel.none);
      expect(actions.done, ['play']);
      await tester.pump(
        const Duration(seconds: 10),
      ); // The controls' own timer.
    });

    testWidgets('a double tap seeks', (tester) async {
      final actions = await pump(tester);
      await tester.tapAt(const Offset(600, 300));
      await tester.tapAt(const Offset(600, 300));
      expect(actions.done, [10]);
      await tester.pump(
        const Duration(seconds: 10),
      ); // The controls' own timer.
      expect(actions.done, [10]);
    });

    testWidgets('a second thumb landing early still counts as a tap', (
      tester,
    ) async {
      final actions = await pump(tester);
      final a = await tester.startGesture(const Offset(600, 200));
      final b = await tester.startGesture(const Offset(600, 400));
      await a.up();
      await b.up();
      await tester.pump(const Duration(milliseconds: 400));
      expect(actions.done, isNotEmpty);
      expect(actions.done, isNot(contains(isA<PictureSize>())));
      await tester.pump(
        const Duration(seconds: 10),
      ); // The controls' own timer.
    });

    testWidgets('a mouse still plays at once', (tester) async {
      final actions = await pump(tester);
      await tester.tapAt(const Offset(100, 100), kind: PointerDeviceKind.mouse);
      expect(actions.done, ['play']);
      await tester.pump(const Duration(milliseconds: 400));
    });
  });

  testWidgets('W changes the size, once a press', (tester) async {
    final actions = _Actions(), focus = FocusNode();
    addTearDown(actions.ui.dispose);
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: PlayerShortcuts(
          actions: actions,
          focusNode: focus,
          child: const SizedBox(),
        ),
      ),
    );
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyW);
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.keyW);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyW);
    expect(actions.done, ['cycle']);
    await tester.pump(const Duration(seconds: 10)); // The controls' own timer.
  });

  playerTest('a remote changes the picture', (tester, player) async {
    await player.openAndWatch();
    final picture = player.engine.picture;
    player.ui.toggle(PlayerPanel.settings);
    await settleTv(tester);
    await press(tester, Remote.down, times: 2);
    expect(focusedLabel(), 'Picture, Fit');
    await press(tester, Remote.select);
    expect(focusedLabel(), 'Fit');
    await press(tester, Remote.down);
    await press(tester, Remote.select);
    expect(picture.size, PictureSize.fill);
    expect(player.ui.feedback!.label, 'Fill');
    await press(tester, Remote.down, times: 2);
    await press(tester, Remote.select);
    expect(focusedLabel(), 'Original');
    await press(tester, Remote.down, times: 2);
    await press(tester, Remote.select);
    expect(picture.title.aspect, PictureAspect.fourThree);
    expect(picture.titleId, 'tt1', reason: 'the series, not the episode');
    await player.back();
    expect(focusedLabel(), 'Aspect ratio, 4:3');
    expect(find.bySemanticsLabel('Video compatibility, Auto'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.add_rounded));
    await settleTv(tester);
    expect(find.text('105%'), findsOneWidget);
    await tester.tap(find.text('105%'));
    await settleTv(tester);
    expect(picture.title.zoom, 100);
  });

  playerTest('deinterlacing says why it cannot be used', (
    tester,
    player,
  ) async {
    player.engine.currentVideoCompatibility = const VideoCompatibility(
      decoder: VideoDecoderMode.hardware,
    );
    await player.openAndWatch();
    player.ui.openSettings(PlayerSettingsPage.picture);
    await settleTv(tester);
    expect(find.text('Unavailable'), findsOneWidget);
    expect(find.textContaining('choose Hardware copy'), findsOneWidget);
    await expectRemoteReachesAll(tester);
    await tester.tap(find.text('Deinterlacing'));
    await settleTv(tester);
    expect(player.ui.settingsPage, PlayerSettingsPage.picture);
  });

  playerTest('the docked player fits, in the chosen shape', (
    tester,
    player,
  ) async {
    await player.openAndWatch();
    player.engine.picture
      ..setSize(PictureSize.fill)
      ..setAspect(PictureAspect.fourThree)
      ..setZoom(150);
    await tester.pump();
    PictureFrame frame() => tester.widget(find.byType(PictureFrame));
    expect(frame().size, PictureSize.fill);
    expect(frame().zoom, 1.5);
    player.container.read(playerViewProvider.notifier).minimize();
    await settleTv(tester);
    expect(frame().size, PictureSize.fit);
    expect(frame().zoom, 1);
    expect(frame().aspect, 4 / 3);
  });
}
