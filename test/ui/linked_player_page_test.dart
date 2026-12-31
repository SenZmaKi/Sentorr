import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/app/services.dart';
import 'package:sentorr/imdb/models.dart';
import 'package:sentorr/player/engine.dart';
import 'package:sentorr/player/linked/linked_player.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/player/queue_builder.dart';
import 'package:sentorr/player/session.dart';
import 'package:sentorr/player/stream/stream_status.dart';
import 'package:sentorr/settings/models.dart';
import 'package:sentorr/shared/android_tv.dart';
import 'package:sentorr/shared/errors/error_reports.dart';
import 'package:sentorr/shared/net/net.dart';
import 'package:sentorr/skip/provider.dart';
import 'package:sentorr/sync/commands/receiver.dart';
import 'package:sentorr/sync/models.dart';
import 'package:sentorr/sync/session/shared_session.dart';
import 'package:sentorr/ui/components/buttons.dart';
import 'package:sentorr/ui/components/remote/remote.dart';
import 'package:sentorr/ui/pages/player/end_screen.dart';
import 'package:sentorr/ui/pages/player/mini_chrome.dart';
import 'package:sentorr/ui/pages/player/player_host.dart';
import 'package:sentorr/ui/pages/player/player_page.dart';
import 'package:sentorr/ui/pages/player/seek_bar.dart';
import 'package:sentorr/ui/pages/player/volume_control.dart';
import 'package:sentorr/ui/shared/layout/adaptive.dart';
import 'package:sentorr/ui/shared/player_view.dart';
import 'package:sentorr/ui/shared/theme/theme.dart';

import '../support/fake_following.dart';
import '../support/fake_history.dart';
import '../support/fake_imdb.dart';
import '../support/fake_library.dart';
import '../support/fake_lists.dart';
import '../support/fake_sync.dart';
import '../support/linked_devices.dart';
import '../support/linked_tv.dart';
import '../support/tv.dart';
import 'player_tv_support.dart' show TvDetection, TvEngine, TvPlayer, TvSession;

/// The app on one device while a TV plays, down to what reaches the TV.
void main() {
  late LinkedDevices devices;
  late LinkedTv tv;
  late NetworkClient network;

  ProviderContainer app() => devices.phone.container;

  Future<void> pump(
    WidgetTester tester, {
    Size size = const Size(1280, 720),
    InputMode input = InputMode.pointer,
    Brightness brightness = Brightness.dark,
    double text = 1,
    PlaybackEngine? engine,
    AppSettings settings = const AppSettings(),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    network = NetworkClient(http2: false, logging: false);
    devices = LinkedDevices(
      tester,
      onPhone: [
        ...watchListsOverrides(),
        ...followedSeriesOverrides(),
        ...syncOverrides(
          devices: [
            PairedDevice(
              id: 'tv',
              name: 'TV',
              certificatePem: '',
              pairedAt: DateTime(2026),
            ),
          ],
        ),
        ...libraryOverrides(),
        ...watchHistoryOverrides(),
        imdbRepositoryProvider.overrideWithValue(
          FakeImdbRepository(
            seasons: {
              'tt1': [1],
            },
            episodes: {
              'tt1/1': [
                for (var i = 1; i <= 4; i++)
                  ImdbEpisode(
                    title: ImdbTitle(id: 'tt10$i', title: 'Episode $i'),
                    seasonNumber: 1,
                    episodeNumber: i,
                  ),
              ],
            },
          ),
        ),
        playerSessionProvider.overrideWith(TvSession.new),
        initialSettingsProvider.overrideWithValue(settings),
        networkClientProvider.overrideWithValue(network),
        playbackEngineProvider.overrideWith(
          (ref) => engine ?? (throw StateError('an engine was asked for')),
        ),
        skipDetectionProvider.overrideWith(
          (ref) => engine == null
              ? throw StateError('skip detection was asked for')
              : TvDetection(),
        ),
      ],
    );
    devices.connect();
    tv = LinkedTv(devices.tv.container, TvPlayer.episodes(3));
    final app = Center(
      child: InitialFocus(
        child: SButton(label: 'Browse', onPressed: () {}),
      ),
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: devices.phone.container,
        child: MaterialApp(
          theme: buildSentorrTheme(brightness, input: input),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(text)),
            child: AdaptiveScope(
              input: input,
              child: RemoteHost(child: child!),
            ),
          ),
          home: Scaffold(
            body: PlayerHost(child: PageFocus(child: app)),
          ),
        ),
      ),
    );
    await devices.pass(settle);
  }

  /// Long enough for what animates once.
  Future<void> rest() => devices.pass(const Duration(milliseconds: 600));

  Future<void> close(WidgetTester tester) async {
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    devices.dispose();
    network.close();
    await tester.pump(const Duration(minutes: 1));
  }

  Future<void> openFull(WidgetTester tester) async {
    tv.says();
    await rest();
    app().read(playerViewProvider.notifier).expand();
    await rest();
    expect(find.text('On Living room TV'), findsOneWidget);
  }

  testWidgets('the page commands the TV, and shows it at once', (tester) async {
    await pump(tester);
    await openFull(tester);

    await tester.tap(find.byTooltip('Pause (k)'));
    await tester.pump();
    expect(find.byTooltip('Play (k)'), findsOneWidget);
    await rest();
    expect(tv.asked, ['pause']);
    tv
      ..received.clear()
      ..says(status: SessionStatus.paused);
    await rest();
    expect(find.byTooltip('Play (k)'), findsOneWidget);

    await tester.tapAt(tester.getCenter(find.byType(SeekBar)));
    await tester.pump();
    expect(find.textContaining('30:00'), findsWidgets);
    await rest();
    expect(tv.asked.last, 'seek');
    expect(tv.received.last.arguments['positionMs'], closeTo(1800000, 30000));

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pump();
    expect(
      tester.widget<VolumeControl>(find.byType(VolumeControl)).volume,
      105,
    );
    await rest();
    expect(tv.received.last.arguments['volume'], 105);

    await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
    await rest();
    expect(tv.asked.last, 'captions');
    expect(tv.received.last.arguments['on'], isTrue);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyN);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();
    expect(find.textContaining('Episode 2'), findsWidgets);
    await rest();
    expect(tv.asked.last, 'next');
    expect(tv.received.last.arguments['after'], 'tt101');
    await rest();
    await close(tester);
  });

  testWidgets('a refusal puts the page right and says why', (tester) async {
    await pump(tester);
    await openFull(tester);
    tv.answer = (_) => const CommandReply.refused('The TV is busy.');
    await tester.tap(find.byTooltip('Pause (k)'));
    await devices.pass(const Duration(milliseconds: 100));
    expect(find.byTooltip('Pause (k)'), findsOneWidget);
    expect(find.text('The TV is busy.'), findsOneWidget);
    await devices.pass(const Duration(seconds: 2));
    await close(tester);
  });

  testWidgets('it docks by itself, and only leaves when put away', (
    tester,
  ) async {
    await pump(tester);
    final browse = FocusManager.instance.primaryFocus;
    tv.says();
    await rest();
    expect(find.byType(MiniChrome), findsOneWidget);
    expect(find.text('Living room TV'), findsOneWidget);
    expect(FocusManager.instance.primaryFocus, browse);

    // Closing the full page docks it.
    app().read(playerViewProvider.notifier).expand();
    await rest();
    await tester.tap(find.byTooltip('Back to browsing (i)'));
    await rest();
    expect(find.byType(MiniChrome), findsOneWidget);
    final pointer = await tester.createGesture(kind: .mouse);
    await pointer.addPointer(location: Offset.zero);
    await pointer.moveTo(tester.getCenter(find.byType(MiniChrome)));
    await rest();
    await tester.tap(find.byTooltip('Hide'));
    await pointer.removePointer();
    await rest();
    expect(find.byType(PlayerPage), findsNothing);
    tv.says(position: const Duration(minutes: 30));
    await rest();
    expect(find.byType(PlayerPage), findsNothing);
    expect(tv.asked, isEmpty);
    tv.says(id: 's2');
    await rest();
    expect(find.byType(MiniChrome), findsOneWidget);
    await close(tester);
  });

  testWidgets('stopping it on the TV is its own button', (tester) async {
    await pump(tester);
    await openFull(tester);
    await tester.tap(find.text('Stop on Living room TV'));
    await rest();
    expect(tv.asked, ['close']);
    expect(find.byType(PlayerPage), findsNothing);
    await close(tester);
  });

  for (final (name, status, there) in [
    ('end', SessionStatus.ended, find.byType(EndScreen)),
    ('failure', SessionStatus.failed, find.text('Try again')),
  ]) {
    testWidgets('the $name screen stops the TV, or says why not', (
      tester,
    ) async {
      // Where the end screen has least room.
      await pump(tester, size: const Size(360, 700), input: InputMode.touch);
      await openFull(tester);
      tv.says(index: 2, status: status, position: const Duration(hours: 1));
      await rest();
      expect(there, findsOneWidget);
      // Over the one beneath.
      final stop = find.text('Stop on Living room TV').last;
      await tester.ensureVisible(stop);

      final problems = <String>[];
      final reports = ErrorReports.stream.listen(
        (r) => problems.add('${r.title}: ${r.message}'),
      );
      tv.answer = (_) => CommandReply.refused('The $name is not over.');
      await tester.tap(stop);
      await rest();
      expect(tv.asked, ['close']);
      expect(problems, [
        'Couldn’t stop playback on Living room TV: The $name is not over.',
      ]);
      expect(there, findsOneWidget);
      unawaited(reports.cancel());

      tv.answer = (_) => const CommandReply.done();
      await tester.tap(find.text('Stop on Living room TV').last);
      await rest();
      expect(tv.asked, ['close', 'close']);
      expect(find.byType(PlayerPage), findsNothing);
      await close(tester);
    });
  }

  testWidgets('a phone has the TV’s volume in sight', (tester) async {
    await pump(tester, size: const Size(360, 700), input: InputMode.touch);
    await openFull(tester);
    final slider = find.byType(Slider);
    await tester.tapAt(tester.getCenter(slider));
    await rest();
    expect(tv.asked.last, 'volume');
    // Half of its normal level, not of the loudest there is.
    expect(tv.received.last.arguments['volume'], closeTo(50, 3));
    tv.says(volume: 50);
    await rest();
    await tester.tapAt(tester.getTopRight(slider) + const Offset(-4, 20));
    await rest();
    expect(tv.received.last.arguments['volume'], 100);
    await tester.tap(find.byTooltip('Mute'));
    await rest();
    expect(tv.asked.last, 'mute');
    await close(tester);
  });

  testWidgets('leaving the app leaves the TV playing', (tester) async {
    await pump(tester);
    await openFull(tester);
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
      await devices.pass(const Duration(milliseconds: 50));
    }
    await rest();
    expect(tv.asked, isEmpty);
    await close(tester);
  });

  testWidgets('a lost link shows, then ends the page; so does the TV', (
    tester,
  ) async {
    await pump(tester);
    await openFull(tester);
    await devices.phone.hub.links['tv']!.close();
    await rest();
    expect(find.text('Living room TV is out of reach'), findsOneWidget);
    await devices.pass(LinkedPlayer.patience);
    await rest();
    expect(find.byType(PlayerPage), findsNothing);

    devices.connect();
    await rest();
    expect(find.byType(MiniChrome), findsOneWidget);
    tv.close();
    await rest();
    expect(find.byType(PlayerPage), findsNothing);
    await close(tester);
  });

  testWidgets('the end there shows here, and playing again asks the TV', (
    tester,
  ) async {
    await pump(tester);
    await openFull(tester);
    tv.says(
      index: 2,
      status: SessionStatus.ended,
      position: const Duration(hours: 1),
    );
    await rest();
    expect(find.byType(EndScreen), findsOneWidget);
    await tester.tap(find.textContaining('Replay'));
    await devices.pass(const Duration(milliseconds: 300));
    expect(tv.asked, ['seek', 'play']);
    tv.says(index: 2, position: Duration.zero);
    await rest();
    expect(find.byType(EndScreen), findsNothing);
    await rest();
    await close(tester);
  });

  testWidgets('an episode outside its queue plays nowhere', (tester) async {
    await pump(tester);
    await openFull(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyQ);
    await rest();
    expect(
      find.text(
        'Only episodes in the queue on Living room TV can be played there.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.textContaining('Episode 4').last);
    await rest();
    expect(tv.asked, isEmpty);
    expect(app().read(playerSessionProvider), isNull);
    await close(tester);
  });

  testWidgets('what plays here is not taken over', (tester) async {
    final engine = TvEngine();
    await pump(tester, engine: engine);
    app()
        .read(playerSessionProvider.notifier)
        .play(
          PlayTitle(ImdbTitle(id: 'tt9', title: 'Mine')),
          queue: PlayQueue(
            items: [
              PlaybackItem(
                title: ImdbTitle(id: 'tt9', title: 'Mine'),
              ),
            ],
            index: 0,
            kind: QueueKind.recommendations,
          ),
        );
    await rest();
    tv.says();
    await rest();
    expect(app().read(linkedPlaybackProvider), isNull);
    expect(app().read(playerViewProvider), PlayerView.full);
    expect(find.text('Mine'), findsWidgets);
    expect(find.textContaining('Living room TV'), findsNothing);
    app().read(playerSessionProvider.notifier).close();
    await rest();
    expect(app().read(playerViewProvider), PlayerView.mini);
    expect(find.text('Living room TV'), findsOneWidget);
    await close(tester);
    engine.dispose();
    await tester.pump(const Duration(minutes: 1));
  });

  testWidgets('Play on the lock screen outlasts pausing out of sight', (
    tester,
  ) async {
    final engine = TvEngine();
    await pump(
      tester,
      engine: engine,
      settings: const AppSettings(
        streaming: StreamingSettings(pauseOnFocusLoss: true),
      ),
    );
    void become(List<AppLifecycleState> states) =>
        states.forEach(tester.binding.handleAppLifecycleStateChanged);
    app()
        .read(playerSessionProvider.notifier)
        .play(
          PlayTitle(ImdbTitle(id: 'tt9', title: 'Mine')),
          queue: PlayQueue(
            items: TvPlayer.episodes(2),
            index: 0,
            kind: QueueKind.recommendations,
          ),
        );
    await rest();
    engine.streaming.status.value = const StreamStatus(
      stage: StreamStage.streaming,
    );
    engine.playback.emitPlaying(true);
    await rest();
    become([AppLifecycleState.inactive, AppLifecycleState.hidden]);
    await rest();
    expect(engine.state.playing, isFalse);
    expect(engine.intent.allowed(), isFalse);

    // As the media controls do.
    engine.intent.outside = true;
    await engine.intent.play();
    become([AppLifecycleState.paused, AppLifecycleState.hidden]);
    await rest();
    expect(engine.state.playing, isTrue);
    // The next episode may start as well.
    expect(engine.intent.allowed(), isTrue);

    become([AppLifecycleState.inactive, AppLifecycleState.resumed]);
    await rest();
    expect(engine.state.playing, isTrue);
    become([AppLifecycleState.inactive, AppLifecycleState.hidden]);
    await rest();
    expect(engine.state.playing, isFalse);
    become([AppLifecycleState.inactive, AppLifecycleState.resumed]);
    app().read(playerSessionProvider.notifier).close();
    await rest();
    await close(tester);
    engine.dispose();
    await tester.pump(const Duration(minutes: 1));
  });

  for (final brightness in Brightness.values) {
    testWidgets('it fits a phone with large text in $brightness', (
      tester,
    ) async {
      await loadTvFonts();
      await pump(
        tester,
        size: const Size(360, 700),
        input: InputMode.touch,
        brightness: brightness,
        text: 2,
      );
      await openFull(tester);
      await devices.pass(const Duration(seconds: 8));
      // Still there: there is no picture to clear the way for.
      await tester.tap(find.byTooltip('Pause'));
      await rest();
      await tester.tap(find.text('Stop on Living room TV'));
      await rest();
      expect(tv.asked, ['pause', 'close']);
      await close(tester);
    });
  }

  testWidgets('a TV remote reaches everything and Back lets go', (
    tester,
  ) async {
    isAndroidTv = true;
    addTearDown(() => isAndroidTv = false);
    await pump(tester, size: tvSize, input: InputMode.remote);
    tv.says();
    await rest();
    expect(find.byType(PlayerPage), findsNothing);
    app().read(playerViewProvider.notifier).openLinked('tv');
    await rest();
    expect(focusedLabel(), contains('Pause'));
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await rest();
    expect(tv.asked, ['pause']);
    for (var i = 0; i < 4 && focusedLabel() != 'Stop on Living room TV'; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
      await rest();
    }
    expect(focusedLabel(), 'Stop on Living room TV');
    await tester.binding.handlePopRoute();
    await rest();
    expect(find.byType(PlayerPage), findsNothing);
    expect(tv.asked, ['pause']);
    await close(tester);
  });
}
