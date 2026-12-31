import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/sync/link/link.dart';
import 'package:sentorr/sync/devices.dart';
import 'package:sentorr/sync/session/device_info.dart';
import 'package:sentorr/ui/components/devices/device_button.dart';
import 'package:sentorr/ui/components/devices/device_picker.dart';
import 'package:sentorr/ui/components/devices/place_row.dart';
import 'package:sentorr/ui/components/remote/remote.dart';
import 'package:sentorr/ui/shared/layout/adaptive.dart';
import 'package:sentorr/ui/shared/theme/theme.dart';

import '../support/household.dart';
import '../support/tv.dart';

void main() {
  late Member tv, laptop;
  late List<String> events;
  late ValueNotifier<PlaceState> state;

  // Within the test: its clock must drive the links too.
  void prepare() {
    tv = Member('Living room', DeviceKind.tv, playing: 'Severance');
    laptop = Member('Laptop', DeviceKind.computer);
    events = [];
    state = ValueNotifier(const PlaceState());
    addTearDown(state.dispose);
  }

  Widget button() => ValueListenableBuilder(
    valueListenable: state,
    builder: (context, state, _) => Center(
      child: DeviceButton(
        state: state,
        onOpened: () => events.add('opened'),
        onChoose: (place) => events.add('chose ${place.name}'),
        onClosed: (place) => events.add('closed ${place?.name}'),
      ),
    ),
  );

  Future<void> pumpPhone(
    WidgetTester tester,
    Household home, {
    Size size = const Size(360, 740),
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: home.container,
        child: MaterialApp(
          theme: buildSentorrTheme(Brightness.dark, input: InputMode.touch),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: AdaptiveScope(input: InputMode.touch, child: child!),
          ),
          home: Scaffold(body: button()),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> open(WidgetTester tester) async {
    await tester.tap(find.byType(DeviceButton));
    await tester.pumpAndSettle();
  }

  List<String> names(WidgetTester tester) => [
    for (final row in tester.widgetList<PlaceRow>(find.byType(PlaceRow)))
      row.name,
  ];

  testWidgets('a device leaving and returning stays where it was', (
    tester,
  ) async {
    prepare();
    final home = Household([tv, laptop])
      ..arrive(laptop)
      ..arrive(tv);
    await pumpPhone(tester, home);
    await open(tester);
    expect(names(tester), ['My phone', 'Living room', 'Laptop']);
    expect(find.text('Playing Severance'), findsOneWidget);
    final below = tester.getRect(find.text('Laptop'));

    home.leave(tv);
    await tester.pumpAndSettle();
    expect(names(tester), ['My phone', 'Living room', 'Laptop']);
    expect(find.text('Asleep'), findsOneWidget);
    expect(find.byIcon(Icons.tv_rounded), findsOneWidget);
    expect(tester.getRect(find.text('Laptop')), below);

    await tester.tap(find.text('Living room'));
    await tester.pumpAndSettle();
    expect(events, ['opened'], reason: 'it cannot be chosen asleep');

    home.arrive(tv);
    await tester.pumpAndSettle();
    expect(find.text('Asleep'), findsNothing);
    expect(tester.getRect(find.text('Laptop')), below);
    await tester.tap(find.text('Living room'));
    await tester.pump();
    expect(events, ['opened', 'chose Living room', 'closed Living room']);
  });

  testWidgets('a device unpaired while open does not move the others', (
    tester,
  ) async {
    prepare();
    final home = Household([tv, laptop])
      ..arrive(laptop)
      ..arrive(tv);
    await pumpPhone(tester, home);
    await open(tester);
    final below = tester.getRect(find.text('Laptop'));
    await home.container.read(devicesProvider.notifier).remove(tv.name);
    await tester.pumpAndSettle();
    expect(tester.getRect(find.text('Laptop')), below);
    await tester.tap(find.text('Living room'));
    await tester.pumpAndSettle();
    expect(events, ['opened']);
  });

  testWidgets('one tap chooses, and a second does not close the page', (
    tester,
  ) async {
    prepare();
    final home = Household([tv, laptop])
      ..arrive(tv)
      ..arrive(laptop);
    await pumpPhone(tester, home);
    await open(tester);
    final other = tester.getCenter(find.text('Laptop'));
    await tester.tap(find.text('Living room'));
    await tester.tapAt(other);
    await tester.pumpAndSettle();
    expect(find.byType(DeviceButton), findsOneWidget);
    expect(events, ['opened', 'chose Living room', 'closed Living room']);
  });

  testWidgets('a device that cannot play says so', (tester) async {
    prepare();
    final remote = Member(
      'Tablet',
      DeviceKind.tablet,
      capabilities: const {LinkCapability.control},
    );
    await pumpPhone(tester, Household([remote])..arrive(remote));
    await open(tester);
    expect(find.text("Can't play video"), findsOneWidget);
    await tester.tap(find.text('Tablet'));
    await tester.pumpAndSettle();
    expect(events, ['opened']);
  });

  testWidgets('an open picker follows a move being prepared and failing', (
    tester,
  ) async {
    prepare();
    final semantics = tester.ensureSemantics();
    final home = Household([tv])..arrive(tv);
    await pumpPhone(tester, home);
    await open(tester);

    state.value = const PlaceState(preparing: 'Living room');
    await tester.pumpAndSettle();
    expect(find.text('Getting ready'), findsOneWidget);
    // Playback is still here.
    expect(
      tester.getSemantics(find.bySemanticsLabel('My phone, This device')),
      isSemantics(isSelected: true),
    );

    state.value = const PlaceState(
      failure: (placeId: 'Living room', reason: 'The video did not open.'),
    );
    await tester.pumpAndSettle();
    expect(
      tester.getSemantics(
        find.bySemanticsLabel('Living room, The video did not open.'),
      ),
      isSemantics(isLiveRegion: true, isSelected: false, isEnabled: true),
    );
    Navigator.of(tester.element(find.byType(DevicePicker))).pop();
    await tester.pumpAndSettle();
    expect(events, ['opened', 'closed null']);
    expect(
      find.bySemanticsLabel(
        "Couldn't play on Living room. The video did not open.",
      ),
      findsOneWidget,
    );
    semantics.dispose();
  });

  testWidgets('no devices: no button, and the picker offers pairing', (
    tester,
  ) async {
    prepare();
    final home = Household([]);
    await pumpPhone(tester, home);
    expect(find.byType(IconButton), findsNothing);
    expect(tester.getSize(find.byType(DeviceButton)), Size.zero);

    showDevicePicker(
      tester.element(find.byType(DeviceButton)),
      state: state,
      onChoose: (_) {},
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pair a device'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Pair a device'), findsNWidgets(2));
    Navigator.of(tester.element(find.byType(DevicePicker))).pop();
    await tester.pumpAndSettle();
    expect(find.text('Pair a device'), findsOneWidget);
  });

  testWidgets('long names and large text fit a small phone', (tester) async {
    prepare();
    final long = Member(
      'The big television in the downstairs living room',
      DeviceKind.tv,
      playing: 'The Lord of the Rings: The Fellowship of the Ring',
    );
    final home = Household([long, laptop])..arrive(long);
    await pumpPhone(tester, home, size: const Size(320, 480), textScale: 2);
    await open(tester);
    expect(tester.takeException(), isNull);
    await tester.scrollUntilVisible(
      find.text('Laptop'),
      100,
      scrollable: find.descendant(
        of: find.byType(DevicePicker),
        matching: find.byType(Scrollable),
      ),
    );
  });

  testWidgets('a keyboard starts on the current place', (tester) async {
    prepare();
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    state.value = const PlaceState(current: 'Living room');
    final home = Household([tv, laptop])
      ..arrive(tv)
      ..arrive(laptop);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: home.container,
        child: MaterialApp(
          theme: buildSentorrTheme(Brightness.dark),
          home: AdaptiveScope(
            input: InputMode.pointer,
            child: Scaffold(body: button()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await open(tester);
    expect(focusedLabel(), 'Living room, Playing Severance');
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets('a remote starts on the current place and chooses', (
    tester,
  ) async {
    prepare();
    state.value = const PlaceState(current: 'Living room');
    final phone = Member('Phone', DeviceKind.phone);
    final home = Household([tv, phone, laptop])
      ..arrive(tv)
      ..arrive(laptop);
    await pumpTv(
      tester,
      InitialFocus(child: button()),
      container: home.container,
    );
    await press(tester, Remote.select);
    expect(focusedLabel(), 'Living room, Playing Severance');

    // Down passes the sleeping phone.
    await press(tester, Remote.down);
    expect(focusedLabel(), 'Laptop');
    // It leaves under the viewer's focus, which must not be lost.
    home.leave(laptop);
    await settleTv(tester);
    expectFocusVisible();
    await press(tester, Remote.select);
    expect(events, ['opened']);

    home.arrive(laptop);
    await settleTv(tester);
    await press(tester, Remote.select);
    expect(events, ['opened', 'chose Laptop', 'closed Laptop']);
    expect(focusedLabel(), 'Plays on Living room');

    await press(tester, Remote.select);
    await expectRemoteReachesAll(tester);
  });
}
