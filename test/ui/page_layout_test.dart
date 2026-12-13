import 'package:sentorr/ui/shared/title_route.dart';
import 'package:flutter/material.dart';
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

import 'package:sentorr/ui/shared/layout/adaptive.dart';
import 'package:sentorr/ui/pages/player/player_layout.dart';

import '../support/viewports.dart';

Widget _app(TestViewport viewport, Brightness brightness) => ProviderScope(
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
    builder: (context, child) => withInput(viewport, child!),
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
  final cases = [
    ('phone portrait', InputMode.touch, 1.0, Brightness.dark),
    ('phone landscape small', InputMode.touch, 2.0, Brightness.dark),
    ('tablet portrait', InputMode.touch, 1.0, Brightness.dark),
    ('tablet landscape', InputMode.touch, 2.0, Brightness.dark),
    ('small window', InputMode.pointer, 1.0, Brightness.dark),
    ('laptop', InputMode.pointer, 2.0, Brightness.dark),
    ('desktop', InputMode.pointer, 1.0, Brightness.dark),
    ('phone tall', InputMode.touch, 1.0, Brightness.light),
    ('tablet portrait', InputMode.remote, 1.0, Brightness.dark),
  ];
  for (final (name, input, scale, brightness) in cases) {
    testWidgets('$name / $input / $scale text / $brightness pages', (
      tester,
    ) async {
      final size = viewports.firstWhere((v) => v.name == name).size;
      final viewport = (name: name, size: size, input: input);
      useViewport(tester, viewport);
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(_app(viewport, brightness));
      final container = ProviderScope.containerOf(
        tester.element(find.byType(AppShell)),
      );
      for (final (destination, page) in [
        (AppDestination.home, HomePage),
        (AppDestination.search, SearchPage),
        (AppDestination.settings, SettingsPage),
      ]) {
        await tester.tap(
          find.byWidgetPredicate(
            (w) =>
                (w is RailNavItem && w.label == destination.label) ||
                (w is BottomNavItem && w.label == destination.label),
          ),
        );
        await tester.pumpAndSettle();
        expect(container.read(appDestinationProvider), destination);
        expect(find.byType(page).hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull, reason: destination.label);
      }
      container
          .read(openRoutesProvider.notifier)
          .open(fakeTitle(2, series: true));
      await tester.pumpAndSettle();
      expect(find.byType(TitlePage), findsOneWidget);
      expect(tester.takeException(), isNull, reason: 'title page');
    });
  }

  test('layout classifications preserve width and height boundaries', () {
    for (final (width, expected) in [
      (599.0, WidthClass.compact),
      (600.0, WidthClass.medium),
      (959.0, WidthClass.medium),
      (960.0, WidthClass.expanded),
      (1439.0, WidthClass.expanded),
      (1440.0, WidthClass.large),
    ]) {
      expect(LayoutSize(Size(width, 800)).width, expected, reason: '$width');
    }
    for (final (height, shape) in [
      (479.0, PlayerShape.short),
      (480.0, PlayerShape.regular),
    ]) {
      final size = Size(960, height);
      expect(LayoutSize(size).short, height < 480);
      expect(PlayerLayout(size, InputMode.pointer).shape, shape);
    }
    expect(
      PlayerLayout(const Size(599, 479), InputMode.touch).shape,
      PlayerShape.compact,
    );
    expect(
      PlayerLayout(const Size(1440, 800), InputMode.pointer).shape,
      PlayerShape.wide,
    );
  });
}
