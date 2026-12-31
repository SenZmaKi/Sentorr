import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/app/services.dart';
import 'package:sentorr/player/engine.dart';
import 'package:sentorr/settings/models.dart';
import 'package:sentorr/settings/notifier.dart';
import 'package:sentorr/ui/pages/player/local_actions.dart';
import 'package:sentorr/ui/pages/player/player_ui.dart';
import 'package:sentorr/ui/pages/player/video_compatibility_menu.dart';
import 'package:sentorr/ui/shared/theme/theme.dart';

class _Settings extends SettingsNotifier {
  @override
  Future<void> update(AppSettings Function(AppSettings current) change) async {
    state = change(state);
  }
}

class _Engine implements PlaybackEngine {
  @override
  VideoCompatibility currentVideoCompatibility = const VideoCompatibility();

  bool reject = false;
  int attempts = 0;

  @override
  bool get videoCompatibilityNeedsRecovery => false;

  @override
  VideoFormat? videoFormat;

  @override
  bool usingVideoFallback = false;

  VideoDecoderMode? active;

  @override
  Future<VideoDecoderMode?> activeVideoDecoder() async => active;

  @override
  Future<void> updateVideoCompatibility(VideoCompatibility config) async {
    attempts++;
    if (reject) throw StateError('Decoder failed');
    currentVideoCompatibility = config;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Actions implements LocalPlayerActions {
  _Actions(this.engine);

  @override
  final _Engine engine;

  @override
  final ui = PlayerUi();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<ProviderContainer> _mount(
  WidgetTester tester,
  _Engine engine, [
  StreamingSettings streaming = const StreamingSettings(),
]) async {
  final actions = _Actions(engine);
  addTearDown(actions.ui.dispose);
  final container = ProviderContainer(
    overrides: [
      initialSettingsProvider.overrideWithValue(
        const AppSettings().copyWith(streaming: streaming),
      ),
      settingsProvider.overrideWith(_Settings.new),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: buildSentorrTheme(Brightness.dark),
        home: Scaffold(body: VideoCompatibilityMenu(actions: actions)),
      ),
    ),
  );
  return container;
}

void main() {
  testWidgets('a choice is saved for the open format alone', (tester) async {
    final engine = _Engine()..videoFormat = VideoFormat.av1;
    final container = await _mount(tester, engine);
    await tester.tap(find.text('Software'));
    await tester.pumpAndSettle();
    expect(find.text('Saved for AV1 videos'), findsOneWidget);
    final streaming = container.read(settingsProvider).streaming;
    const software = VideoCompatibility(decoder: VideoDecoderMode.software);
    expect(streaming.videoCompatibilityFor(VideoFormat.av1), software);
    expect(
      streaming.videoCompatibilityFor(VideoFormat.hevc),
      const VideoCompatibility(),
    );
  });

  testWidgets('Auto says how the video is really decoded', (tester) async {
    final engine = _Engine()..active = VideoDecoderMode.software;
    await _mount(tester, engine);
    await tester.pumpAndSettle();
    expect(find.text('Auto (Software)'), findsOneWidget);
    await tester.tap(find.text('Hardware'));
    await tester.pumpAndSettle();
    expect(find.text('Auto'), findsOneWidget);
  });

  testWidgets('says when the video could not use its choice', (tester) async {
    const direct = VideoCompatibility(
      decoder: VideoDecoderMode.hardware,
      renderer: VideoRendererMode.directSurface,
    );
    final engine = _Engine()
      ..videoFormat = VideoFormat.av1
      ..usingVideoFallback = true;
    await _mount(
      tester,
      engine,
      const StreamingSettings(videoCompatibility: direct),
    );
    expect(
      find.textContaining('cannot play this video, so it is using GPU'),
      findsOneWidget,
    );
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('applies a decoder and persists only a successful switch', (
    tester,
  ) async {
    final engine = _Engine();
    final container = await _mount(tester, engine);

    await tester.tap(find.text('Software'));
    await tester.pumpAndSettle();
    const software = VideoCompatibility(decoder: VideoDecoderMode.software);
    expect(engine.currentVideoCompatibility, software);
    expect(
      container.read(settingsProvider).streaming.videoCompatibility,
      software,
    );
    expect(find.text('Configuration saved'), findsOneWidget);

    // The selected mode can be retried when a native rollback was incomplete.
    await tester.tap(find.text('Software'));
    await tester.pumpAndSettle();
    expect(engine.attempts, 2);
    expect(find.text('Configuration applied'), findsOneWidget);

    engine.reject = true;
    await tester.tap(find.text('Hardware'));
    await tester.pumpAndSettle();
    expect(engine.currentVideoCompatibility, software);
    expect(
      container.read(settingsProvider).streaming.videoCompatibility,
      software,
    );
    expect(find.text('Could not switch video configuration'), findsOneWidget);
  });
}
