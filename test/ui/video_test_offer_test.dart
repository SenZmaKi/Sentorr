import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/app/services.dart';
import 'package:sentorr/player/compatibility_probe.dart';
import 'package:sentorr/player/launch.dart';
import 'package:sentorr/player/queue_builder.dart';
import 'package:sentorr/settings/models.dart';
import 'package:sentorr/settings/notifier.dart';
import 'package:sentorr/ui/components/video_test_offer.dart';
import 'package:sentorr/ui/shared/theme/theme.dart';

import '../support/fake_imdb.dart';

class _Settings extends SettingsNotifier {
  @override
  Future<void> update(AppSettings Function(AppSettings current) change) async {
    state = change(state);
  }
}

/// Everything works in the first configuration tried.
class _Probe extends CompatibilityProbe {
  _Probe({required super.onVideo, required super.onClip});

  @override
  Future<Map<CompatibilityClip, CompatibilityResult>?> test(
    VideoCompatibility config,
    int order, {
    List<CompatibilityClip> clips = CompatibilityClip.values,
    Future<void> Function()? review,
  }) async {
    if (review != null) await review();
    return {
      for (final clip in clips)
        clip: CompatibilityResult(
          config: config,
          order: order,
          hardware: true,
          droppedFrames: 0,
          patternMismatch: false,
        ),
    };
  }
}

void main() {
  const offer = 'Get the best picture on this device';
  const later = 'You can test later';

  Future<ProviderContainer> mount(
    WidgetTester tester, {
    bool offered = false,
  }) async {
    final container = ProviderContainer(
      overrides: [
        initialSettingsProvider.overrideWithValue(
          const AppSettings().copyWith(
            streaming: StreamingSettings(videoTestOffered: offered),
          ),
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
          home: const VideoTestOffer(
            probeFactory: _Probe.new,
            child: Scaffold(),
          ),
        ),
      ),
    );
    return container;
  }

  final request = PlayTitle(fakeTitle(2));
  bool launched(ProviderContainer container) =>
      container.read(playbackLaunchProvider)?.request == request;

  testWidgets('declining explains where to find it, then plays', (
    tester,
  ) async {
    final container = await mount(tester);
    container.read(playbackLaunchProvider.notifier).start(request);
    await tester.pumpAndSettle();
    expect(find.text(offer), findsOneWidget);
    expect(launched(container), isFalse);
    expect(container.read(settingsProvider).streaming.videoTestOffered, isTrue);

    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();
    expect(find.text(later), findsOneWidget);
    expect(
      find.textContaining('Settings → Streaming → Video compatibility'),
      findsOneWidget,
    );
    expect(launched(container), isFalse);
    await tester.tap(find.text('Got it'));
    await tester.pumpAndSettle();
    expect(launched(container), isTrue);

    container.read(playbackLaunchProvider.notifier)
      ..cancel()
      ..start(request);
    await tester.pumpAndSettle();
    expect(find.text(offer), findsNothing);
    expect(launched(container), isTrue);
  });

  testWidgets('accepting runs the test, then plays', (tester) async {
    final container = await mount(tester);
    container.read(playbackLaunchProvider.notifier).start(request);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Run test'));
    await tester.pumpAndSettle();
    expect(find.text('Did the video look right?'), findsOneWidget);
    expect(launched(container), isFalse);
    await tester.tap(find.text('Looks good'));
    await tester.pumpAndSettle();
    expect(launched(container), isFalse);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.text(later), findsNothing);
    expect(launched(container), isTrue);
  });

  testWidgets('is not offered again on a later start', (tester) async {
    final container = await mount(tester, offered: true);
    container.read(playbackLaunchProvider.notifier).start(request);
    await tester.pumpAndSettle();
    expect(find.text(offer), findsNothing);
    expect(launched(container), isTrue);
  });
}
