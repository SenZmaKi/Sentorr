import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/app/services.dart';
import 'package:sentorr/player/engine.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/player/playback_controls.dart';
import 'package:sentorr/player/queue_builder.dart';
import 'package:sentorr/player/session.dart';
import 'package:sentorr/settings/models.dart';
import 'package:sentorr/shared/net/net.dart';
import 'package:sentorr/skip/provider.dart';
import 'package:sentorr/ui/pages/player/player_page.dart';
import 'package:sentorr/ui/pages/player/seek_bar.dart';
import 'package:sentorr/ui/pages/player/up_next_card.dart';
import 'package:sentorr/ui/pages/player/volume_control.dart';
import 'package:sentorr/ui/shared/layout/adaptive.dart';
import 'package:sentorr/ui/shared/player_view.dart';
import 'package:sentorr/ui/shared/theme/theme.dart';

import '../support/fake_controls.dart';
import '../support/fake_following.dart';
import '../support/fake_history.dart';
import '../support/fake_imdb.dart';
import '../support/fake_library.dart';
import '../support/fake_lists.dart';
import '../support/fake_sync.dart';
import 'player_tv_support.dart' show TvPlayer;

/// The whole player page, driving playback it has no engine for.
void main() {
  late FakeControls controls;
  late ProviderContainer container;

  /// Long enough for what animates once; the loading bars never stop.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final episodes = TvPlayer.episodes(3);
    controls = FakeControls(
      PlayerSession(
        request: PlayTitle(episodes.first.series!),
        queue: PlayQueue(items: episodes, index: 0, kind: QueueKind.episodes),
      ),
    );
    final network = NetworkClient(http2: false, logging: false);
    addTearDown(network.close);
    container = ProviderContainer(
      overrides: [
        ...watchListsOverrides(),
        ...followedSeriesOverrides(),
        ...syncOverrides(),
        ...libraryOverrides(),
        ...watchHistoryOverrides(),
        imdbRepositoryProvider.overrideWithValue(FakeImdbRepository()),
        initialSettingsProvider.overrideWithValue(const AppSettings()),
        networkClientProvider.overrideWithValue(network),
        playbackControlsProvider.overrideWithValue(controls),
        playbackEngineProvider.overrideWith(
          (ref) => throw StateError('an engine was asked for'),
        ),
        skipDetectionProvider.overrideWith(
          (ref) => throw StateError('skip detection was asked for'),
        ),
      ],
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: AdaptiveScope(
          input: InputMode.pointer,
          child: MaterialApp(
            theme: buildSentorrTheme(Brightness.dark),
            home: const Scaffold(body: PlayerPage()),
          ),
        ),
      ),
    );
    await settle(tester);
  }

  /// Unmounts the page before its timers are checked for.
  Future<void> close(WidgetTester tester) async {
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    container.dispose();
    await tester.pump(const Duration(minutes: 1));
  }

  testWidgets('buttons, seek bar and keys command playback elsewhere', (
    tester,
  ) async {
    await open(tester);

    /// The commands since last asked.
    List<String> given() {
      final since = [...controls.commands];
      controls.commands.clear();
      return since;
    }

    await tester.tap(find.byTooltip('Pause (k)'));
    await settle(tester);
    expect(given(), ['pause']);
    await tester.tap(find.byTooltip('Play (k)'));
    await settle(tester);
    expect(given(), ['play']);

    await tester.tapAt(tester.getCenter(find.byType(SeekBar)));
    await settle(tester);
    expect(given(), ['seek 1200']);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyL);
    expect(given(), ['seek 1210']);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    expect(given(), ['volume 105']);
    expect(
      tester.widget<VolumeControl>(find.byType(VolumeControl)).volume,
      105,
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.keyM);
    await tester.pump();
    expect(given(), ['mute']);
    expect(find.text('0%'), findsOneWidget);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyN);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await settle(tester);
    expect(given(), ['next']);
    expect(find.textContaining('Episode 2'), findsWidgets);
    await close(tester);
  });

  testWidgets('tracks are chosen, and what needs the picture is left out', (
    tester,
  ) async {
    await open(tester);
    controls.tracks.value = const PlaybackTracks(
      audio: [MediaTrack('a1', 'English'), MediaTrack('a2', 'Japanese')],
      playing: MediaTrack('a1', 'English'),
    );
    controls.captions.value = const PlaybackCaptions(
      tracks: [CaptionTrack('c1', 'French', file: true)],
    );
    await settle(tester);
    expect(find.byTooltip('Torrents (t)'), findsNothing);
    await tester.tap(find.byTooltip('Settings (s)'));
    await settle(tester);
    expect(find.text('Picture'), findsNothing);
    await tester.tap(find.textContaining('Audio'));
    await settle(tester);
    await tester.tap(find.text('Japanese'));
    expect(controls.commands, ['audio a2']);
    controls.commands.clear();
    await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
    await settle(tester);
    expect(find.textContaining('Load subtitle'), findsNothing);
    await tester.tap(find.text('French'));
    await settle(tester);
    await tester.tap(find.text('Off'));
    expect(controls.commands, ['captions c1', 'captions off']);
    await close(tester);
  });

  testWidgets('the Up next card and docked player work elsewhere too', (
    tester,
  ) async {
    await open(tester);
    controls.position.value = const Duration(minutes: 39, seconds: 45);
    await settle(tester);
    expect(find.byType(UpNextCard), findsOneWidget);
    // Whether the next item starts at the end is the other device's to say.
    controls.completed.value = true;
    await settle(tester);
    expect(controls.commands, isEmpty);

    controls.completed.value = false;
    container.read(playerViewProvider.notifier).minimize();
    await settle(tester);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(const Offset(640, 360));
    await settle(tester);
    await tester.tap(find.byTooltip('Next'));
    expect(controls.commands, ['next']);
    await mouse.removePointer();
    await close(tester);
  });
}
