import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/app/services.dart';
import 'package:sentorr/player/launch.dart';
import 'package:sentorr/player/linked/linked_player.dart';
import 'package:sentorr/player/local_controls.dart';
import 'package:sentorr/player/queue_builder.dart';
import 'package:sentorr/shared/net/net.dart';
import 'package:sentorr/skip/provider.dart';
import 'package:sentorr/sync/session/shared_session.dart';
import 'package:sentorr/titles/pick_up.dart';
import 'package:sentorr/ui/components/buttons.dart';
import 'package:sentorr/ui/components/devices/device_button.dart';
import 'package:sentorr/ui/components/devices/place_row.dart';
import 'package:sentorr/ui/components/error_toasts.dart';
import 'package:sentorr/ui/components/remote/remote.dart';
import 'package:sentorr/ui/pages/home/bring_here.dart';
import 'package:sentorr/ui/pages/home/home_layout.dart';
import 'package:sentorr/ui/pages/player/player_host.dart';
import 'package:sentorr/ui/pages/title/play_action.dart';
import 'package:sentorr/ui/shared/layout/adaptive.dart';
import 'package:sentorr/ui/shared/player_view.dart';
import 'package:sentorr/ui/shared/theme/theme.dart';

import '../support/fake_following.dart';
import '../support/fake_history.dart';
import '../support/fake_imdb.dart';
import '../support/fake_library.dart';
import '../support/fake_lists.dart';
import '../support/moving_devices.dart';
import 'player_tv_support.dart' show TvDetection;

/// The app on a phone, moving playback to a TV and back.
void main() {
  late MovingDevices devices;
  late NetworkClient network;

  Future<void> pump(
    WidgetTester tester, {
    Widget? app,
    InputMode input = InputMode.touch,
  }) async {
    tester.view.physicalSize = const Size(1000, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    network = NetworkClient(http2: false, logging: false);
    devices = MovingDevices(
      tester,
      ['phone', 'tv'],
      onPhone: [
        ...watchListsOverrides(),
        ...followedSeriesOverrides(),
        ...libraryOverrides(),
        ...watchHistoryOverrides(),
        imdbRepositoryProvider.overrideWithValue(FakeImdbRepository()),
        networkClientProvider.overrideWithValue(network),
        skipDetectionProvider.overrideWithValue(TvDetection()),
        pickUpProvider('tt1').overrideWith((ref) async => null),
      ],
      onTv: [playbackLaunchProvider.overrideWith(_Launch.new)],
    )..connect('phone', 'tv');
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: devices['phone'].container,
        child: MaterialApp(
          theme: buildSentorrTheme(Brightness.dark, input: input),
          builder: (context, child) => AdaptiveScope(
            input: input,
            child: RemoteHost(child: ErrorToasts(child: child!)),
          ),
          home: Scaffold(body: PlayerHost(child: app ?? const SizedBox())),
        ),
      ),
    );
    await devices.pass(const Duration(milliseconds: 300));
  }

  Future<void> choose(WidgetTester tester, String name) async {
    if (find.byType(DeviceButton).hitTestable().evaluate().isEmpty) {
      // The bars have gone.
      await tester.tapAt(const Offset(500, 250));
      await devices.pass(const Duration(milliseconds: 500));
    }
    await tester.tap(find.byType(DeviceButton));
    await devices.pass(const Duration(milliseconds: 600));
    await tester.tap(find.widgetWithText(PlaceRow, name));
    await devices.pass(const Duration(seconds: 2));
  }

  Future<void> close(WidgetTester tester) async {
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    devices.dispose();
    network.close();
    await tester.pump(const Duration(minutes: 2));
  }

  testWidgets('a film goes to the TV and back, with the player there '
      'all along', (tester) async {
    await pump(tester);
    final phone = devices['phone'], tv = devices['tv'];
    phone.play();
    await devices.pass(const Duration(seconds: 1));
    expect(phone.plays, isTrue);

    // Lock screen controls go after a second with neither.
    var gap = 0, longest = 0;
    final open = phone.container.read(openLocalControlsProvider);
    devices.onStep = () {
      final any =
          open.value != null ||
          phone.container.read(linkedPlaybackProvider) != null;
      gap = any ? 0 : gap + 1;
      longest = max(longest, gap);
    };

    await choose(tester, 'tv');
    expect(tv.plays, isTrue);
    expect(phone.session, isNull);
    expect(find.text('On tv'), findsOneWidget);
    expect(phone.container.read(playerViewProvider), PlayerView.full);

    await choose(tester, 'phone');
    expect(phone.plays, isTrue);
    expect(tv.session, isNull);
    expect(find.text('On tv'), findsNothing);
    expect(phone.container.read(playerViewProvider), PlayerView.full);
    expect(phone.position, greaterThan(const Duration(minutes: 10)));
    expect(devices.clashed, isFalse);
    expect(longest, lessThan(20));
    await close(tester);
  });

  testWidgets('a move that fails says so once the picker has gone', (
    tester,
  ) async {
    await pump(tester);
    final phone = devices['phone'];
    devices['tv'].prepare = (engine) => engine.native.stalls = true;
    phone.play();
    await devices.pass(const Duration(seconds: 1));
    await choose(tester, 'tv');
    await devices.pass(const Duration(seconds: 3));
    expect(find.byType(PlaceRow), findsNothing);
    expect(find.text("Couldn't play on tv"), findsOneWidget);
    expect(phone.plays, isTrue);
    expect(devices['tv'].session, isNull);
    await devices.pass(const Duration(seconds: 13));
    await close(tester);
  });

  testWidgets('Play on the TV from a title, with its remote here', (
    tester,
  ) async {
    final film = fakeTitle(1);
    await pump(
      tester,
      app: Center(
        child: PlayAction(title: film, onCaughtUp: () {}),
      ),
    );
    final phone = devices['phone'], tv = devices['tv'];
    await choose(tester, 'tv');
    final launch =
        tv.container.read(playbackLaunchProvider.notifier) as _Launch;
    expect(launch.asked!.subject.id, film.id);
    expect(phone.container.read(playerOpenProvider), isFalse);

    // Once it has found something to play.
    tv.play(request: launch.asked);
    await devices.pass(const Duration(seconds: 1));
    expect(phone.container.read(playerViewProvider), PlayerView.full);
    expect(find.text('On tv'), findsOneWidget);
    expect(
      phone.container.read(linkedPlaybackProvider)!.session.status,
      SessionStatus.playing,
    );
    expect(phone.session, isNull);
    await close(tester);
  });

  testWidgets("a television's Home brings playback to it", (tester) async {
    await pump(
      tester,
      input: InputMode.remote,
      app: HomeLayout(
        layout: LayoutSize(Size(1000, 700)),
        textScaler: TextScaler.noScaling,
        tv: true,
        child: const BringHere(),
      ),
    );
    // Here the one with a page is the television.
    final television = devices['phone'], other = devices['tv'];
    expect(find.byType(SButton), findsNothing);
    other.play();
    await devices.pass(const Duration(seconds: 1));
    await tester.tap(find.textContaining('from tv'));
    await devices.pass(const Duration(seconds: 4));
    expect(television.plays, isTrue);
    expect(other.session, isNull);
    expect(devices.clashed, isFalse);
    await close(tester);
  });
}

class _Launch extends PlaybackLaunchNotifier {
  PlayRequest? asked;

  @override
  void start(PlayRequest request, {String? early, Duration? at}) {
    asked = request;
  }
}
