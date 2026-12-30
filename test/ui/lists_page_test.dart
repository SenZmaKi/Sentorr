import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/app/services.dart';
import 'package:sentorr/imdb/models.dart';
import 'package:sentorr/lists/models.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/settings/models.dart';
import 'package:sentorr/ui/components/cards/poster_card.dart';
import 'package:sentorr/ui/pages/lists/list_grid.dart';
import 'package:sentorr/ui/pages/lists/list_filter.dart';
import 'package:sentorr/ui/pages/lists/new_episodes_panel.dart';
import 'package:sentorr/ui/pages/lists/list_sections.dart';
import 'package:sentorr/ui/pages/lists/lists_page.dart';
import 'package:sentorr/ui/shared/theme/theme.dart';
import 'package:sentorr/watching/models.dart';

import '../support/fake_collections.dart';
import '../support/fake_following.dart';
import '../support/fake_history.dart';
import '../support/fake_imdb.dart';
import '../support/fake_library.dart';
import '../support/fake_lists.dart';
import '../support/fake_sync.dart';

void main() {
  final now = DateTime.now();
  final titles = [for (var i = 1; i <= 8; i++) fakeTitle(i, series: i.isEven)];
  Widget app() => ProviderScope(
    overrides: [
      initialSettingsProvider.overrideWithValue(const AppSettings()),
      ...watchListsOverrides([
        for (final (i, t) in titles.indexed)
          ListEntry(
            title: t,
            status: WatchStatus.values[i % WatchStatus.values.length],
            updatedAt: now,
          ),
      ]),
      ...followedSeriesOverrides([following(titles[5], episode: 2)]),
      ...syncOverrides(),
      ...libraryOverrides(),
      ...watchHistoryOverrides([
        WatchEntry.of(
          PlaybackItem(title: titles[0]),
          position: const Duration(minutes: 30),
          duration: const Duration(hours: 2),
        ),
      ]),
      imdbRepositoryProvider.overrideWithValue(FakeImdbRepository()),
    ],
    child: MaterialApp(
      theme: buildSentorrTheme(Brightness.dark),
      home: const Scaffold(body: ListsPage()),
    ),
  );

  testWidgets('a collection folds into one poster that opens', (tester) async {
    tester.view.physicalSize = const Size(1440, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final movies = [
      for (final n in [21, 22, 23, 24]) fakeTitle(n),
    ];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          collectionPlaces({'tt24': '2003-01-01', 'tt21': '2006-01-01'}),
          initialSettingsProvider.overrideWithValue(const AppSettings()),
          ...watchListsOverrides(),
          ...followedSeriesOverrides(),
          ...watchHistoryOverrides(),
          ...syncOverrides(),
          imdbRepositoryProvider.overrideWithValue(FakeImdbRepository()),
          ...libraryOverrides(),
        ],
        child: MaterialApp(
          theme: buildSentorrTheme(Brightness.dark),
          home: Scaffold(
            body: CustomScrollView(
              slivers: [
                ListGrid(
                  status: WatchStatus.planned,
                  entries: [
                    for (final t in movies)
                      ListEntry(
                        title: t,
                        status: WatchStatus.planned,
                        updatedAt: now,
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    List<String> shown() => [
      for (final card in tester.widgetList<PosterCard>(find.byType(PosterCard)))
        card.title,
    ];
    expect(shown(), ['Pirates', 'Title 22', 'Title 23']);
    await tester.tap(find.text('Pirates'));
    await tester.pumpAndSettle();
    expect(shown(), [
      'Pirates',
      'Title 24',
      'Title 21',
      'Title 22',
      'Title 23',
    ]);
    await tester.tap(find.text('Pirates'));
    await tester.pumpAndSettle();
    expect(shown(), ['Pirates', 'Title 22', 'Title 23']);
    expect(tester.takeException(), isNull);
  });

  for (final size in const [Size(390, 844), Size(800, 900), Size(1440, 1000)]) {
    testWidgets('every lists section lays out at ${size.width} wide', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(app());
      final container = ProviderScope.containerOf(
        tester.element(find.byType(ListsPage)),
      );
      for (final section in ListsSection.values) {
        container.read(listsSectionProvider.notifier).pick(section);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: section.name);
      }
    });
  }

  Widget many(List<ImdbTitle> planned, {TextScaler? scaler}) => ProviderScope(
    overrides: [
      collectionPlaces(const {}),
      initialSettingsProvider.overrideWithValue(const AppSettings()),
      ...watchListsOverrides([
        for (final t in planned)
          ListEntry(title: t, status: WatchStatus.planned, updatedAt: now),
      ]),
      ...followedSeriesOverrides(),
      ...syncOverrides(),
      ...libraryOverrides(),
      ...watchHistoryOverrides(),
      imdbRepositoryProvider.overrideWithValue(FakeImdbRepository()),
    ],
    child: MaterialApp(
      theme: buildSentorrTheme(Brightness.dark),
      home: const Scaffold(body: ListsPage()),
    ),
  );

  testWidgets('a long list builds as it scrolls and can be searched', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      many([for (var n = 1; n <= 300; n++) fakeTitle(n, series: n.isEven)]),
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(ListsPage)),
    );
    container.read(listsSectionProvider.notifier).pick(ListsSection.planned);
    await tester.pumpAndSettle();
    final cards = find.byType(PosterCard);
    expect(cards.evaluate().length, lessThan(60));

    await tester.enterText(find.byType(EditableText), 'title 88');
    await tester.pumpAndSettle();
    // 88, 188 and 288, all series.
    expect(cards, findsNWidgets(3));
    container.read(listFilterProvider.notifier).change(kind: ListKind.movies);
    await tester.pumpAndSettle();
    expect(cards, findsNothing);
    await tester.tap(find.text('Show all'));
    await tester.pumpAndSettle();
    expect(cards, findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('tabs stay in reach on a phone however far it scrolled', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(many([for (var n = 1; n <= 60; n++) fakeTitle(n)]));
    ProviderScope.containerOf(tester.element(find.byType(ListsPage)))
        .read(listsSectionProvider.notifier)
        .pick(ListsSection.planned);
    await tester.pumpAndSettle();
    final top = tester.getTopLeft(find.byType(ListTabs));
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -1500));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.byType(ListTabs)), top);
    expect(tester.takeException(), isNull);
  });

  testWidgets('every section is reachable in a short wide window', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 260);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final last = find.text(ListsSection.values.last.label).last;
    await tester.ensureVisible(last);
    await tester.pumpAndSettle();
    await tester.tap(last);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('the New episodes count matches the rows leading the panel', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final show = fakeTitle(2, series: true), quiet = fakeTitle(4, series: true);
    ImdbEpisode episode(int n, int daysAgo) {
      final d = now.subtract(Duration(days: daysAgo));
      return ImdbEpisode(
        title: ImdbTitle(id: 'tt91$n', title: 'Episode $n'),
        seasonNumber: 1,
        episodeNumber: n,
        releaseDate: ImdbDate(year: d.year, month: d.month, day: d.day),
      );
    }

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          collectionPlaces(const {}),
          initialSettingsProvider.overrideWithValue(const AppSettings()),
          ...watchingOverrides([show, quiet]),
          ...followedSeriesOverrides([
            following(show, episode: 1, watchedAt: now),
            following(quiet, episode: 1, watchedAt: now),
          ]),
          ...syncOverrides(),
          ...libraryOverrides(),
          ...watchHistoryOverrides(),
          imdbRepositoryProvider.overrideWithValue(
            FakeImdbRepository(
              trending: [show, quiet],
              seasons: {
                show.id: [1],
                quiet.id: [1],
              },
              episodes: {
                '${show.id}/1': [episode(1, 9), episode(2, 2)],
                '${quiet.id}/1': [episode(1, 9)],
              },
            ),
          ),
        ],
        child: MaterialApp(
          theme: buildSentorrTheme(Brightness.dark),
          home: const Scaffold(body: ListsPage()),
        ),
      ),
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(ListsPage)),
    );
    container
        .read(listsSectionProvider.notifier)
        .pick(ListsSection.newEpisodes);
    await tester.pumpAndSettle();
    expect(container.read(sectionTallyProvider)[ListsSection.newEpisodes], '1');
    expect(find.textContaining('Play S1'), findsOneWidget);
    expect(find.textContaining('Episode 2'), findsOneWidget);
    // Both series keep their switches below.
    expect(find.byType(SeriesSwitches), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });
}
