import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/app/services.dart';
import 'package:sentorr/settings/models.dart';
import 'package:sentorr/ui/components/app_shell.dart';
import 'package:sentorr/ui/components/navigation.dart';
import 'package:sentorr/ui/pages/home/home_page.dart';
import 'package:sentorr/ui/pages/search/search_page.dart';
import 'package:sentorr/ui/pages/settings/settings_page.dart';
import 'package:sentorr/ui/pages/person/person_page.dart';
import 'package:sentorr/ui/pages/title/title_page.dart';
import 'package:sentorr/ui/shared/theme/theme.dart';

import '../support/fake_following.dart';
import '../support/fake_lists.dart';
import '../support/fake_library.dart';
import '../support/fake_sync.dart';
import '../support/fake_history.dart';
import '../support/fake_imdb.dart';

Widget _app(Brightness brightness) => ProviderScope(
  overrides: [
    initialSettingsProvider.overrideWithValue(const AppSettings()),
    ...watchListsOverrides(),
    ...followedSeriesOverrides(),
    ...syncOverrides(),
    ...libraryOverrides(),
    ...watchHistoryOverrides(),
    imdbRepositoryProvider.overrideWithValue(FakeImdbRepository()),
  ],
  child: MaterialApp(
    theme: buildSentorrTheme(brightness),
    home: AppShell(
      pages: const {
        AppDestination.home: HomePage(),
        AppDestination.search: SearchPage(),
        AppDestination.settings: SettingsPage(),
      },
      titlePage: (route) => TitlePage(route: route),
      personPage: (route) => PersonPage(route: route),
    ),
  ),
);

void main() {
  for (final (name, size) in [
    ('compact', const Size(390, 844)),
    ('rail', const Size(800, 900)),
    ('desktop', const Size(1440, 1000)),
  ]) {
    testWidgets('every destination lays out at $name width', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      for (final brightness in Brightness.values) {
        await tester.pumpWidget(_app(brightness));
        for (final d in AppDestination.values) {
          await tester.tap(
            find.byWidgetPredicate(
              (w) =>
                  (w is RailNavItem && w.label == d.label) ||
                  (w is BottomNavItem && w.label == d.label),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }
      }
    });
  }

  testWidgets('system Back returns to Home before leaving', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(Brightness.dark));
    final container = ProviderScope.containerOf(
      tester.element(find.byType(AppShell)),
    );
    container.read(appDestinationProvider.notifier).go(AppDestination.settings);
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(container.read(appDestinationProvider), AppDestination.home);
  });

  testWidgets('Back leaves an open settings category for the list first', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(Brightness.dark));
    final container = ProviderScope.containerOf(
      tester.element(find.byType(AppShell)),
    );
    container.read(appDestinationProvider.notifier).go(AppDestination.settings);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Finding torrents'));
    await tester.pumpAndSettle();
    expect(find.text('All settings'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(container.read(appDestinationProvider), AppDestination.settings);
    expect(find.text('All settings'), findsNothing);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(container.read(appDestinationProvider), AppDestination.home);
  });

  testWidgets('desktop Back returns Search to Home, after its field', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(_app(Brightness.dark));
    final container = ProviderScope.containerOf(
      tester.element(find.byType(AppShell)),
    );
    Future<void> search() async {
      container.read(appDestinationProvider.notifier).go(AppDestination.search);
      await tester.pumpAndSettle();
    }

    await search();
    final mouse = TestPointer(
      1,
      PointerDeviceKind.mouse,
      null,
      kBackMouseButton,
    );
    await tester.sendEventToBinding(mouse.down(const Offset(700, 500)));
    await tester.sendEventToBinding(mouse.up());
    await tester.pumpAndSettle();
    expect(container.read(appDestinationProvider), AppDestination.home);

    await search();
    await tester.tap(find.byType(EditableText).first);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(container.read(appDestinationProvider), AppDestination.search);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(container.read(appDestinationProvider), AppDestination.home);
  });
}
