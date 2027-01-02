import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/app/services.dart';
import 'package:sentorr/imdb/models.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/settings/models.dart';
import 'package:sentorr/ui/pages/lists/history/history_row.dart';
import 'package:sentorr/ui/pages/lists/history/history_strip.dart';
import 'package:sentorr/ui/pages/lists/list_sections.dart';
import 'package:sentorr/ui/pages/lists/lists_page.dart';
import 'package:sentorr/ui/shared/layout/adaptive.dart';
import 'package:sentorr/ui/shared/theme/theme.dart';
import 'package:sentorr/watching/models.dart';
import 'package:sentorr/watching/notifier.dart';

import '../support/fake_collections.dart';
import '../support/fake_following.dart';
import '../support/fake_history.dart';
import '../support/fake_imdb.dart';
import '../support/fake_library.dart';
import '../support/fake_lists.dart';
import '../support/fake_sync.dart';
import '../support/tv.dart';

final _series = fakeTitle(2, series: true);

/// Three episodes in a row today, and a movie left partway three days ago.
List<WatchEntry> _entries() {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  return [
    for (final n in [3, 2, 1])
      WatchEntry.of(
        PlaybackItem(
          title: ImdbTitle(id: 'tt2$n', title: 'Episode $n'),
          series: _series,
          season: 1,
          episode: n,
        ),
        position: const Duration(minutes: 40),
        duration: const Duration(minutes: 40),
        at: today.add(Duration(minutes: n)),
        revision: 10 + n,
      ),
    WatchEntry.of(
      PlaybackItem(title: fakeTitle(1)),
      position: const Duration(minutes: 30),
      duration: const Duration(hours: 2),
      at: DateTime(now.year, now.month, now.day - 3, 20),
      revision: 5,
    ),
  ];
}

ProviderContainer _container() {
  final container = ProviderContainer(
    overrides: [
      collectionPlaces(const {}),
      initialSettingsProvider.overrideWithValue(const AppSettings()),
      ...watchListsOverrides(),
      ...followedSeriesOverrides(),
      ...syncOverrides(),
      ...libraryOverrides(),
      ...watchHistoryOverrides(_entries()),
      imdbRepositoryProvider.overrideWithValue(FakeImdbRepository()),
    ],
  );
  addTearDown(container.dispose);
  container.read(listsSectionProvider.notifier).pick(ListsSection.history);
  return container;
}

Future<ProviderContainer> _pump(
  WidgetTester tester,
  Size size, {
  InputMode input = InputMode.pointer,
  double scale = 1,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  final container = _container();
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: buildSentorrTheme(Brightness.dark, input: input),
        builder: (_, child) => AdaptiveScope(input: input, child: child!),
        home: const Scaffold(body: ListsPage()),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

List<String> _ids(ProviderContainer c) => [
  for (final e in c.read(watchHistoryProvider)) e.id,
];

Finder _row(String title) => find.ancestor(
  of: find.textContaining(title, findRichText: true),
  matching: find.byType(HistoryRow),
);

void main() {
  testWidgets('a run unfolds, and one episode of it is removed', (
    tester,
  ) async {
    final container = await _pump(tester, const Size(1440, 1000));
    expect(find.byType(HistoryRow), findsNWidgets(2));
    await tester.tap(find.textContaining('E1–E3'));
    await tester.pumpAndSettle();
    expect(find.byType(HistoryRow), findsNWidgets(5));

    final remove = find.descendant(
      of: _row('Episode 2'),
      matching: find.byTooltip('Remove from history'),
    );
    await tester.tap(remove);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(_ids(container), hasLength(4));
    await tester.tap(remove);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();
    expect(_ids(container), ['tt23', 'tt21', 'tt1']);
    expect(find.textContaining('E1, E3'), findsOneWidget);
  });

  testWidgets('picking a day shows only it, and picking it again all', (
    tester,
  ) async {
    await _pump(tester, const Size(1440, 1000));
    final strip = tester.getRect(find.byType(HistoryStrip));
    // Fourteen days: today is the last column.
    final today = Offset(strip.right - strip.width / 28, strip.top + 60);
    await tester.tapAt(today);
    await tester.pumpAndSettle();
    expect(find.byType(HistoryRow), findsOneWidget);
    expect(_row(_series.title), findsOneWidget);
    await tester.tapAt(today);
    await tester.pumpAndSettle();
    expect(find.byType(HistoryRow), findsNWidgets(2));
  });

  testWidgets('several are selected and removed together', (tester) async {
    final container = await _pump(tester, const Size(1440, 1000));
    await tester.tap(find.byTooltip('Select'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Select all'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove 4 entries'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();
    expect(_ids(container), isEmpty);
    expect(find.text('Nothing watched yet'), findsOneWidget);
  });

  testWidgets('each viewing has its own row and is removed alone', (
    tester,
  ) async {
    final container = await _pump(tester, const Size(1440, 1000));
    final history = container.read(watchHistoryProvider.notifier);
    final movie = PlaybackItem(title: fakeTitle(1));
    const length = Duration(hours: 2);
    for (final minutes in [118, 40]) {
      await history.record(
        movie,
        position: Duration(minutes: minutes),
        duration: length,
      );
    }
    await tester.pumpAndSettle();
    expect(_row(fakeTitle(1).title), findsNWidgets(2));
    await tester.tap(
      find.descendant(
        of: _row('Watched again'),
        matching: find.byTooltip('Remove from history'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();
    expect(_row(fakeTitle(1).title), findsOneWidget);
    expect(_row('Watched again'), findsNothing);
  });

  testWidgets('fits a phone at twice the text size', (tester) async {
    await _pump(tester, const Size(390, 844), input: InputMode.touch, scale: 2);
    expect(tester.takeException(), isNull);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('a remote reaches all of it and removes an entry', (
    tester,
  ) async {
    final container = _container();
    await pumpTv(
      tester,
      const Padding(
        padding: EdgeInsets.fromLTRB(120, 8, 24, 8),
        child: ListsPage(),
      ),
      container: container,
    );
    await expectRemoteReachesAll(tester);
    // Still on a control of the page: down to the last row, along to its end.
    await press(tester, Remote.left, times: 20);
    await press(tester, Remote.right);
    await press(tester, Remote.down, times: 8);
    expect(focusedLabel(), startsWith(fakeTitle(1).title));
    await press(tester, Remote.right, times: 2);
    expect(focusedLabel(), 'Remove from history');
    await press(tester, Remote.select);
    expect(focusedLabel(), 'Cancel');
    await press(tester, Remote.right);
    await press(tester, Remote.select);
    expect(_ids(container), isNot(contains('tt1')));
    expectFocusVisible();
  });
}
