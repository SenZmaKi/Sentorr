import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/app/services.dart';
import 'package:sentorr/imdb/models.dart';
import 'package:sentorr/settings/models.dart';
import 'package:sentorr/ui/components/app_shell.dart';
import 'package:sentorr/ui/components/cards/person_card.dart';
import 'package:sentorr/ui/pages/download_review/review_host.dart';
import 'package:sentorr/ui/pages/home/home_page.dart';
import 'package:sentorr/ui/pages/person/career_strip.dart';
import 'package:sentorr/ui/pages/person/filmography_row.dart';
import 'package:sentorr/ui/pages/person/person_format.dart';
import 'package:sentorr/ui/pages/person/person_page.dart';
import 'package:sentorr/ui/pages/title/title_page.dart';
import 'package:sentorr/ui/shared/theme/theme.dart';
import 'package:sentorr/ui/shared/title_route.dart';

import '../support/fake_following.dart';
import '../support/fake_history.dart';
import '../support/fake_imdb.dart';
import '../support/fake_library.dart';
import '../support/fake_lists.dart';
import '../support/fake_sync.dart';

const _actor = ImdbPerson(id: 'nm1', name: 'Ada Actor');

ImdbFilmCredit _credit(int n, {String category = 'actor', String? role}) =>
    ImdbFilmCredit(
      title: fakeTitle(n, year: 2000 + n),
      categoryId: category,
      category: category == 'actor' ? 'Actor' : 'Producer',
      characters: [?role],
    );

/// Titles carry Ada in their cast; Ada acted in three and produced one.
class _PeopleImdb extends FakeImdbRepository {
  final personRequests = <String>[];

  @override
  Future<ImdbTitleDetails> getTitleDetails(
    String id, {
    int previewLimit = 10,
    bool refresh = false,
    CancelToken? cancelToken,
  }) async {
    final d = await super.getTitleDetails(id);
    return ImdbTitleDetails(
      title: d.title,
      credits: ImdbPage(
        items: [
          ImdbCredit(
            person: _actor,
            kind: 'Cast',
            categoryId: 'actor',
            category: 'Actor',
            characters: ['The Lead'],
          ),
        ],
      ),
      recommendations: d.recommendations,
      images: d.images,
    );
  }

  @override
  Future<ImdbPersonDetails> getPerson(
    String id, {
    int photoLimit = 20,
    bool refresh = false,
    CancelToken? cancelToken,
  }) async {
    personRequests.add(id);
    return ImdbPersonDetails(
      id: id,
      name: 'Ada Actor',
      bio: 'First paragraph.\n\nSecond paragraph.\n\nThird paragraph.',
      birthDate: const ImdbDate(year: 1980, month: 5, day: 2),
      birthPlace: 'Lisbon, Portugal',
      professions: const ['Actress', 'Producer'],
      prestigiousAward: const ImdbPrestigiousAward(
        name: 'Oscar',
        wins: 1,
        nominations: 3,
      ),
      awardWins: 12,
      awardNominations: 40,
      knownFor: [
        ImdbKnownFor(title: fakeTitle(3), characters: ['Hero']),
      ],
      credits: [
        _credit(3, role: 'Hero'),
        _credit(3, category: 'producer'),
        _credit(2, role: 'Villain'),
        _credit(1, role: 'Kid'),
      ],
      trivia: const ['Learned to fence for a role.'],
      quotes: const ['Every part is a new life.'],
    );
  }
}

Future<(ProviderContainer, _PeopleImdb)> _pump(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1440, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final imdb = _PeopleImdb();
  final container = ProviderContainer(
    overrides: [
      initialSettingsProvider.overrideWithValue(const AppSettings()),
      ...watchListsOverrides(),
      ...followedSeriesOverrides(),
      ...syncOverrides(),
      ...libraryOverrides(),
      ...watchHistoryOverrides(),
      imdbRepositoryProvider.overrideWithValue(imdb),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: buildSentorrTheme(Brightness.dark),
        home: DownloadReviewHost(
          child: AppShell(
            pages: const {AppDestination.home: HomePage()},
            titlePage: (route) => TitlePage(route: route),
            personPage: (route) => PersonPage(route: route),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return (container, imdb);
}

void main() {
  testWidgets('a cast member opens their page over the title, and Back '
      'returns to it', (tester) async {
    final (container, imdb) = await _pump(tester);
    container.read(openRoutesProvider.notifier).open(fakeTitle(1));
    await tester.pumpAndSettle();

    await tester.tap(find.byType(PersonCard));
    await tester.pumpAndSettle();
    expect(imdb.personRequests, ['nm1']);
    expect(find.byType(PersonPage), findsOneWidget);
    expect(find.text('Ada Actor'), findsWidgets);
    expect(
      find.textContaining('Born May 2, 1980 (age', findRichText: true),
      findsOneWidget,
    );
    expect(find.textContaining('Won 1 Oscar of 3 nominations'), findsWidgets);
    expect(find.text('Learned to fence for a role.'), findsOneWidget);
    // The hero carries the biography's opening; the sheet has the rest.
    expect(find.text('First paragraph.'), findsOneWidget);
    expect(find.text('Third paragraph.'), findsNothing);
    await tester.tap(find.text('Biography'));
    await tester.pumpAndSettle();
    expect(find.text('Third paragraph.'), findsOneWidget);
    expect(find.text('Lisbon, Portugal'), findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    expect(find.byType(CareerStrip), findsOneWidget);

    container.read(openRoutesProvider.notifier).back();
    await tester.pumpAndSettle();
    expect(find.byType(PersonPage), findsNothing);
    expect(find.byType(TitlePage), findsOneWidget);
  });

  testWidgets('the filmography lists acting by default, switches role and '
      'opens a title', (tester) async {
    final (container, _) = await _pump(tester);
    container.read(openRoutesProvider.notifier).openPerson(_actor);
    await tester.pumpAndSettle();

    expect(find.byType(FilmographyRow), findsNWidgets(3));
    expect(find.text('Villain'), findsOneWidget);
    await tester.ensureVisible(find.text('Producing  1'));
    await tester.tap(find.text('Producing  1'));
    await tester.pumpAndSettle();
    expect(find.byType(FilmographyRow), findsOneWidget);

    await tester.ensureVisible(find.text('Acting  3'));
    await tester.tap(find.text('Acting  3'));
    await tester.pumpAndSettle();
    final row = find.widgetWithText(FilmographyRow, 'Title 2');
    await tester.ensureVisible(row);
    await tester.tap(row);
    await tester.pumpAndSettle();
    final routes = container.read(openRoutesProvider);
    expect(routes, hasLength(2));
    expect((routes.last as TitleRoute).title.id, 'tt2');
  });

  test('a writer who also created a series has one row naming both', () {
    final credits = [
      ImdbFilmCredit(
        title: fakeTitle(1, series: true),
        categoryId: 'creator',
        category: 'Creator',
      ),
      ImdbFilmCredit(
        title: fakeTitle(1, series: true),
        categoryId: 'writer',
        category: 'Writer',
        jobs: const ['written by'],
      ),
    ];
    final rows = CreditGroup.writing.of(credits);
    expect(rows, hasLength(1));
    expect(roleLabel(rows.single), 'Written by');
  });

  test('life label ages the living and the dead', () {
    final now = DateTime(2026, 12, 12);
    expect(
      lifeLabel(
        ImdbPersonDetails(
          id: 'nm1',
          name: 'A',
          birthDate: const ImdbDate(year: 1930, month: 11, day: 11),
          deathDate: const ImdbDate(year: 2019, month: 3, day: 4),
        ),
        now: now,
      ),
      'Nov 11, 1930 – Mar 4, 2019 (aged 88)',
    );
    expect(
      lifeLabel(
        ImdbPersonDetails(
          id: 'nm1',
          name: 'A',
          birthDate: const ImdbDate(year: 1974, month: 12, day: 13),
        ),
        now: now,
      ),
      'Born Dec 13, 1974 (age 51)',
    );
  });
}
