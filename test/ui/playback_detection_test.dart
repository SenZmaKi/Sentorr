import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/app/services.dart';
import 'package:sentorr/player/compatibility_probe.dart';
import 'package:sentorr/player/queue_builder.dart';
import 'package:sentorr/player/session.dart';
import 'package:sentorr/settings/models.dart';
import 'package:sentorr/settings/notifier.dart';
import 'package:sentorr/ui/components/remote/remote.dart';
import 'package:sentorr/ui/pages/settings/sections/playback_detection_tile.dart';
import 'package:sentorr/ui/pages/settings/settings_search.dart';
import 'package:sentorr/ui/shared/layout/adaptive.dart';
import 'package:sentorr/ui/shared/theme/theme.dart';

import '../support/fake_imdb.dart';

class _Settings extends SettingsNotifier {
  @override
  Future<void> update(AppSettings Function(AppSettings current) change) async {
    state = change(state);
  }
}

class _Session extends PlayerSessionNotifier {
  _Session(this.open);
  final bool open;

  @override
  PlayerSession? build() =>
      open ? PlayerSession(request: PlayTitle(fakeTitle(2))) : null;
}

CompatibilityResult _result(VideoCompatibility config, int order) =>
    CompatibilityResult(
      config: config,
      order: order,
      hardware: config.decoder != VideoDecoderMode.software,
      droppedFrames: 0,
      patternMismatch: false,
    );

typedef _Results = Map<CompatibilityClip, CompatibilityResult>;

/// Auto and Software work; [autoFails] are clips Auto cannot play.
class _Probe extends CompatibilityProbe {
  _Probe({
    required super.onVideo,
    required super.onClip,
    this.autoFails = const {},
  });

  final Set<CompatibilityClip> autoFails;

  @override
  Future<_Results?> test(
    VideoCompatibility config,
    int order, {
    List<CompatibilityClip> clips = CompatibilityClip.values,
    Future<void> Function()? review,
  }) async {
    final auto = config.decoder == VideoDecoderMode.auto;
    if (!auto && config.decoder != VideoDecoderMode.software) return {};
    onClip(clips.last);
    if (review != null) await review();
    return {
      for (final clip in clips)
        if (!auto || !autoFails.contains(clip)) clip: _result(config, order),
    };
  }
}

class _TimeoutProbe extends CompatibilityProbe {
  _TimeoutProbe({required super.onVideo, required super.onClip});

  var calls = 0;
  bool _timedOut = false;

  @override
  bool get initializationTimedOut => _timedOut;

  @override
  Future<_Results?> test(
    VideoCompatibility config,
    int order, {
    List<CompatibilityClip> clips = CompatibilityClip.values,
    Future<void> Function()? review,
  }) async {
    calls++;
    if (calls == 1) {
      return {for (final clip in clips) clip: _result(config, order)};
    }
    _timedOut = true;
    return null;
  }
}

/// Never finishes its first test, as when the app is hidden, until told to.
class _HiddenProbe extends _Probe {
  _HiddenProbe({required super.onVideo, required super.onClip});

  final _hidden = Completer<void>();
  final tested = <VideoCompatibility>[];
  bool _interrupted = false;

  @override
  bool get interrupted => _interrupted;

  @override
  void interrupt() {
    _interrupted = true;
    if (!_hidden.isCompleted) _hidden.complete();
  }

  @override
  Future<_Results?> test(
    VideoCompatibility config,
    int order, {
    List<CompatibilityClip> clips = CompatibilityClip.values,
    Future<void> Function()? review,
  }) async {
    _interrupted = false;
    tested.add(config);
    if (!_hidden.isCompleted) {
      await _hidden.future;
      return null;
    }
    return super.test(config, order, clips: clips, review: review);
  }
}

Future<ProviderContainer> _mount(
  WidgetTester tester, {
  bool active = false,
  InputMode input = InputMode.pointer,
  CompatibilityProbeFactory probeFactory = _Probe.new,
}) async {
  final container = ProviderContainer(
    overrides: [
      playerSessionProvider.overrideWith(() => _Session(active)),
      initialSettingsProvider.overrideWithValue(const AppSettings()),
      settingsProvider.overrideWith(_Settings.new),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: AdaptiveScope(
        input: input,
        child: MaterialApp(
          theme: buildSentorrTheme(Brightness.dark),
          builder: (context, child) => RemoteHost(child: child!),
          home: Scaffold(
            body: PlaybackDetectionTile(probeFactory: probeFactory),
          ),
        ),
      ),
    ),
  );
  return container;
}

void main() {
  test('detect tile is discoverable via settings search', () {
    expect(
      SettingsSearch('detect').score(const PlaybackDetectionTile().terms),
      isPositive,
    );
  });

  testWidgets('detection does not compete with an active player', (
    tester,
  ) async {
    await _mount(tester, active: true);
    expect(
      find.text('Close the player to run the compatibility test.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Detect'));
    await tester.pumpAndSettle();
    expect(find.text('Testing video playback'), findsNothing);
  });

  testWidgets('visual rejection tries next and only confirmation saves', (
    tester,
  ) async {
    final container = await _mount(tester);
    await tester.tap(find.text('Detect'));
    await tester.pumpAndSettle();
    expect(find.text('Did the video look right?'), findsOneWidget);
    expect(
      container.read(settingsProvider).streaming.videoCompatibility,
      const VideoCompatibility(),
    );
    await tester.tap(find.text("Something's wrong"));
    await tester.pumpAndSettle();
    expect(find.textContaining('Software'), findsOneWidget);
    expect(
      container.read(settingsProvider).streaming.videoCompatibility,
      const VideoCompatibility(),
    );
    await tester.tap(find.text('Looks good'));
    await tester.pumpAndSettle();
    expect(find.text("You're all set"), findsOneWidget);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.text('Did the video look right?'), findsNothing);
    expect(
      container.read(settingsProvider).streaming.videoCompatibility,
      const VideoCompatibility(decoder: VideoDecoderMode.software),
    );
  });

  testWidgets('TV remote navigates and confirms the visual result', (
    tester,
  ) async {
    // The test font is wider than the app's, so nothing would fit as it does.
    await tester.runAsync(() async {
      final barlow = FontLoader('Barlow');
      for (final weight in ['Regular', 'Medium', 'SemiBold']) {
        barlow.addFont(rootBundle.load('assets/fonts/Barlow-$weight.ttf'));
      }
      await barlow.load();
    });
    tester.view.physicalSize = const Size(962, 541);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final container = await _mount(tester, input: InputMode.remote);
    Focus.of(tester.element(find.text('Detect'))).requestFocus();
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(find.text('Did the video look right?'), findsOneWidget);
    expect(find.text('Looks good').hitTestable(), findsOneWidget);
    expect(find.text('Stripes or blocks').hitTestable(), findsOneWidget);
    // The remote starts on the main action of each step.
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(find.text("You're all set"), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(find.text('Did the video look right?'), findsNothing);
    expect(
      container.read(settingsProvider).streaming.videoCompatibility,
      const VideoCompatibility(),
    );
  });

  testWidgets(
    'renderer timeout aborts remaining candidates and leaves preference intact',
    (tester) async {
      late _TimeoutProbe probe;
      final container = await _mount(
        tester,
        probeFactory: ({required onVideo, required onClip}) =>
            probe = _TimeoutProbe(onVideo: onVideo, onClip: onClip),
      );
      await tester.tap(find.text('Detect'));
      await tester.pumpAndSettle();
      expect(find.text('Video compatibility test timed out'), findsOneWidget);
      expect(probe.calls, 2);
      expect(find.text('Looks good'), findsNothing);
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      expect(find.text('Video compatibility test timed out'), findsNothing);
      expect(
        container.read(settingsProvider).streaming.videoCompatibility,
        const VideoCompatibility(),
      );
    },
  );

  testWidgets('leaving the app repeats the test instead of failing it', (
    tester,
  ) async {
    late _HiddenProbe probe;
    await _mount(
      tester,
      probeFactory: ({required onVideo, required onClip}) =>
          probe = _HiddenProbe(onVideo: onVideo, onClip: onClip),
    );
    await tester.tap(find.text('Detect'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(probe.tested, hasLength(1));

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.idle();
    expect(probe.interrupted, isFalse, reason: 'still on screen');
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    await tester.idle();
    expect(probe.interrupted, isTrue);
    await tester.binding.delayed(const Duration(minutes: 1));
    expect(probe.tested, hasLength(1), reason: 'waits while hidden');

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(probe.tested[1], probe.tested.first);
    expect(find.text('Did the video look right?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
  });

  testWidgets('a format Auto cannot play gets its own confirmed choice', (
    tester,
  ) async {
    final container = await _mount(
      tester,
      probeFactory: ({required onVideo, required onClip}) => _Probe(
        onVideo: onVideo,
        onClip: onClip,
        autoFails: {CompatibilityClip.av1},
      ),
    );
    await tester.tap(find.text('Detect'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('H.264, HEVC, HEVC 10-bit, VP9'),
      findsOneWidget,
    );
    await tester.tap(find.text('Looks good'));
    await tester.pumpAndSettle();
    expect(find.textContaining('· AV1'), findsOneWidget);
    await tester.tap(find.text('Looks good'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    final streaming = container.read(settingsProvider).streaming;
    expect(streaming.videoCompatibility, const VideoCompatibility());
    expect(streaming.videoFormats.length, 1);
    expect(
      streaming.videoCompatibilityFor(VideoFormat.av1),
      const VideoCompatibility(decoder: VideoDecoderMode.software),
    );
  });

  testWidgets('canceling visual review preserves previous settings', (
    tester,
  ) async {
    final container = await _mount(tester);
    await tester.tap(find.text('Detect'));
    await tester.pumpAndSettle();
    expect(find.text('Did the video look right?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Did the video look right?'), findsNothing);
    expect(
      container.read(settingsProvider).streaming.videoCompatibility,
      const VideoCompatibility(),
    );
  });

  testWidgets('watching again repeats the check without judging it', (
    tester,
  ) async {
    await _mount(tester);
    await tester.tap(find.text('Detect'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Watch again'));
    await tester.pumpAndSettle();
    expect(find.text('Did the video look right?'), findsOneWidget);
    expect(find.textContaining('Auto ('), findsOneWidget);
    await tester.tap(find.text('Looks good'));
    await tester.pumpAndSettle();
    expect(find.text("You're all set"), findsOneWidget);
  });

  testWidgets('one format can be tested again from the summary', (
    tester,
  ) async {
    final container = await _mount(tester);
    await tester.tap(find.text('Detect'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Looks good'));
    await tester.pumpAndSettle();
    expect(find.text('Test again'), findsNWidgets(5));

    // Cancelling a retest goes back to the picks.
    Future<void> retest() async {
      await tester.ensureVisible(find.text('Test again').at(1));
      await tester.tap(find.text('Test again').at(1));
      await tester.pumpAndSettle();
      expect(find.text('Did the video look right?'), findsOneWidget);
      expect(find.textContaining('· HEVC'), findsOneWidget);
    }

    await retest();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text("You're all set"), findsOneWidget);

    await retest();
    await tester.tap(find.text("Something's wrong"));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Looks good'));
    await tester.pumpAndSettle();
    expect(find.text('Software'), findsOneWidget);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    final streaming = container.read(settingsProvider).streaming;
    expect(streaming.videoCompatibility, const VideoCompatibility());
    expect(streaming.videoFormats.length, 1);
    expect(
      streaming.videoCompatibilityFor(VideoFormat.hevc),
      const VideoCompatibility(decoder: VideoDecoderMode.software),
    );
  });
}
