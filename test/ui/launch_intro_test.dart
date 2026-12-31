import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/app/bootstrap.dart';
import 'package:sentorr/app/startup.dart';
import 'package:sentorr/settings/models.dart';
import 'package:sentorr/shared/android_tv.dart';
import 'package:sentorr/ui/components/launch_intro.dart';

import '../support/tv.dart';

void main() {
  const channel = MethodChannel('sentorr/intro');
  final sound = <String>[];

  setUp(() {
    sound.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          sound.add(call.method);
          return true;
        });
  });

  Future<LaunchIntroArt> art(WidgetTester tester) async =>
      (await tester.runAsync(() => LaunchIntroArt.load(Brightness.dark)))!;

  Future<({FocusNode app, List<int> done, void Function() ready})> pump(
    WidgetTester tester, {
    required bool ready,
  }) async {
    final mark = await art(tester), app = FocusNode(), done = <int>[];
    addTearDown(app.dispose);
    final readiness = ValueNotifier(ready);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: ValueListenableBuilder(
          valueListenable: readiness,
          builder: (context, ready, _) => Stack(
            fit: StackFit.expand,
            children: [
              Focus(focusNode: app, autofocus: true, child: const SizedBox()),
              LaunchIntro(art: mark, ready: ready, onDone: () => done.add(1)),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    return (app: app, done: done, ready: () => readiness.value = true);
  }

  testWidgets('plays with its sound, then gives way once', (tester) async {
    final intro = await pump(tester, ready: true);
    expect(sound, ['play']);
    await tester.pump(LaunchIntro.beats ~/ 2);
    expect(intro.done, isEmpty);
    await tester.pumpAndSettle();
    expect(intro.done, [1]);
  });

  testWidgets('holds on the mark until the app is ready', (tester) async {
    final intro = await pump(tester, ready: false);
    await tester.pump(const Duration(seconds: 5));
    expect(intro.done, isEmpty);
    intro.ready();
    await tester.pumpAndSettle();
    expect(intro.done, [1]);
  });

  testWidgets('any key skips it without reaching the app', (tester) async {
    final intro = await pump(tester, ready: true);
    final heard = <KeyEvent>[];
    intro.app.onKeyEvent = (_, event) {
      heard.add(event);
      return KeyEventResult.handled;
    };
    await tester.sendKeyEvent(LogicalKeyboardKey.audioVolumeUp);
    expect(sound, ['play']);
    heard.clear();
    await tester.sendKeyEvent(Remote.select);
    expect(sound, ['play', 'stop']);
    expect(heard, isEmpty);
    // Far sooner than playing it out.
    for (var i = 0; i < 20 && intro.done.isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(intro.done, [1]);
  });

  testWidgets('a touch skips it without reaching the app', (tester) async {
    final intro = await pump(tester, ready: true);
    await tester.tapAt(const Offset(100, 100));
    expect(sound, ['play', 'stop']);
    for (var i = 0; i < 20 && intro.done.isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(intro.done, [1]);
  });

  group('at startup', () {
    Future<void> start(
      WidgetTester tester, {
      required bool tv,
      AppSettings settings = const AppSettings(),
    }) async {
      isAndroidTv = tv;
      addTearDown(() => isAndroidTv = false);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('sentorr/device'),
            (_) async => tv,
          );
      await tester.runAsync(() async {
        await tester.pumpWidget(
          AppStartup(
            initialize: ({onSettingsLoaded}) {
              onSettingsLoaded!(settings);
              return Completer<AppRuntime>().future;
            },
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 200));
      });
      await tester.pump();
    }

    for (final tv in [true, false]) {
      testWidgets('a ${tv ? 'television' : 'phone'} opens with it', (
        tester,
      ) async {
        await start(tester, tv: tv);
        expect(find.byType(LaunchIntro), findsOneWidget);
        await tester.pump(const Duration(seconds: 1));
      }, variant: TargetPlatformVariant.only(TargetPlatform.android));
    }

    testWidgets('a desktop does not', (tester) async {
      await start(tester, tv: false);
      expect(find.byType(LaunchIntro), findsNothing);
    }, variant: TargetPlatformVariant.desktop());

    testWidgets('it can be turned off', (tester) async {
      await start(
        tester,
        tv: true,
        settings: const AppSettings(launchIntro: false),
      );
      expect(find.byType(LaunchIntro), findsNothing);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));
  });
}
