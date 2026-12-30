import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/app/services.dart';
import 'package:sentorr/imdb/models.dart';
import 'package:sentorr/lists/models.dart';
import 'package:sentorr/settings/models.dart';
import 'package:sentorr/shared/net/online.dart';
import 'package:sentorr/ui/components/cards/preview_card.dart';
import 'package:sentorr/ui/pages/person/career_strip.dart';
import 'package:sentorr/ui/pages/person/filmography_row.dart';
import 'package:sentorr/ui/pages/person/person_format.dart';
import 'package:sentorr/ui/pages/person/person_page.dart';
import 'package:sentorr/ui/shared/layout/adaptive.dart';
import 'package:sentorr/ui/shared/theme/theme.dart';
import 'package:sentorr/ui/shared/title_route.dart';

import '../support/fake_following.dart';
import '../support/fake_history.dart';
import '../support/fake_imdb.dart';
import '../support/fake_library.dart';
import '../support/fake_lists.dart';
import '../support/fake_sync.dart';

const _ada = ImdbPerson(id: 'nm1', name: 'Ada');

ImdbFilmCredit _credit(
  int n, {
  String category = 'actor',
  int? episodes,
  bool dated = true,
}) => ImdbFilmCredit(
  title: dated
      ? fakeTitle(n, year: 2000 + n % 20, series: episodes != null)
      : ImdbTitle(id: 'tt$n', title: 'Title $n', typeId: 'movie'),
  categoryId: category,
  category: category,
  episodeCount: episodes,
);

class _People extends FakeImdbRepository {
  _People(this.details);

  /// Null fails the request.
  ImdbPersonDetails? details;
  final refreshes = <bool>[];

  @override
  Future<ImdbPersonDetails> getPerson(
    String id, {
    int photoLimit = 20,
    bool refresh = false,
    CancelToken? cancelToken,
  }) async {
    refreshes.add(refresh);
    return details ?? (throw const ImdbException('down'));
  }

  @override
  Future<ImdbPage<ImdbEpisode>> getPersonEpisodes(
    String id,
    String seriesId,
    List<String> categories, {
    CancelToken? cancelToken,
  }) async => ImdbPage(
    items: [
      ImdbEpisode(
        title: ImdbTitle(id: 'tt500', title: 'The Guest'),
        seasonNumber: 4,
        episodeNumber: 7,
      ),
    ],
    total: 1,
  );
}

class _NoImages extends Fake implements CacheManager {
  @override
  Stream<FileResponse> getFileStream(
    String url, {
    String? key,
    Map<String, String>? headers,
    bool? withProgress,
  }) => Stream.error(Exception('No images in tests'));

  @override
  Future<FileInfo?> getFileFromCache(
    String key, {
    bool ignoreMemCache = false,
  }) async => null;
}

class _Offline extends OnlineNotifier {
  @override
  bool build() => false;
}

ImdbPersonDetails _person({
  List<ImdbFilmCredit> credits = const [],
  List<String> professions = const [],
  List<ImdbImage> images = const [],
  Set<PersonSection> missing = const {},
  String? bio,
}) => ImdbPersonDetails(
  id: 'nm1',
  name: 'Ada',
  bio: bio,
  credits: credits,
  professions: professions,
  images: images,
  imageTotal: images.length,
  missing: missing,
);

void main() {
  Future<ProviderContainer> pump(
    WidgetTester tester,
    _People imdb, {
    InputMode input = InputMode.pointer,
    bool offline = false,
    PersonRoute route = const PersonRoute(_ada),
    List<ListEntry> lists = const [],
  }) async {
    tester.view
      ..physicalSize = const Size(1200, 900)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(
      overrides: [
        initialSettingsProvider.overrideWithValue(const AppSettings()),
        ...watchListsOverrides(lists),
        ...followedSeriesOverrides(),
        ...syncOverrides(),
        ...libraryOverrides(),
        ...watchHistoryOverrides(),
        imdbRepositoryProvider.overrideWithValue(imdb),
        imageCacheProvider.overrideWithValue(_NoImages()),
        if (offline) onlineProvider.overrideWith(_Offline.new),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: AdaptiveScope(
          input: input,
          child: MaterialApp(
            theme: buildSentorrTheme(Brightness.dark),
            home: Scaffold(body: PersonPage(route: route)),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return container;
  }

  testWidgets('an uncached profile offline says so, and trying again asks '
      'IMDb afresh', (tester) async {
    final imdb = _People(null);
    await pump(tester, imdb, offline: true);
    expect(find.textContaining("You're offline"), findsOneWidget);
    imdb.details = _person(credits: [_credit(1)]);
    await tester.ensureVisible(find.text('Try again'));
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(imdb.refreshes.last, isTrue);
    expect(find.byType(FilmographyRow), findsOneWidget);
  });

  testWidgets('a profile without some sections names them and shows the '
      'rest', (tester) async {
    await pump(
      tester,
      _People(_person(credits: [_credit(1)], missing: {PersonSection.photos})),
    );
    expect(find.textContaining('Missing: photos'), findsOneWidget);
    expect(find.byType(FilmographyRow), findsOneWidget);
  });

  testWidgets('no listed work is explained', (tester) async {
    await pump(tester, _People(_person()));
    expect(find.textContaining('has none for Ada'), findsOneWidget);
  });

  testWidgets('a director who acted once opens on directing, unless led '
      'there by a part', (tester) async {
    final details = _person(
      professions: ['Director', 'Actor'],
      credits: [
        _credit(1),
        _credit(2, category: 'director'),
        _credit(3, category: 'director'),
      ],
    );
    await pump(tester, _People(details));
    expect(find.byType(FilmographyRow), findsNWidgets(2));
    await tester.pumpWidget(const SizedBox());
    await pump(
      tester,
      _People(details),
      route: const PersonRoute(_ada, categoryId: 'actor'),
    );
    expect(find.byType(FilmographyRow), findsOneWidget);
  });

  testWidgets('a long filmography grows in steps and folds back to its '
      'head', (tester) async {
    await pump(
      tester,
      _People(_person(credits: [for (var n = 1; n <= 90; n++) _credit(n)])),
    );
    expect(find.byType(FilmographyRow), findsNWidgets(25));
    final more = find.text('Show more (25 of 90)');
    await tester.ensureVisible(more);
    await tester.tap(more);
    await tester.pumpAndSettle();
    expect(find.byType(FilmographyRow), findsNWidgets(75));
    await tester.ensureVisible(find.text('Show fewer'));
    await tester.tap(find.text('Show fewer'));
    await tester.pumpAndSettle();
    expect(find.byType(FilmographyRow), findsNWidgets(25));
    expect(find.text('Top rated first').hitTestable(), findsOneWidget);
  });

  testWidgets('a row shows its list, previews when held, and leads to the '
      'episodes', (tester) async {
    final container = await pump(
      tester,
      _People(_person(credits: [_credit(2, episodes: 1)])),
      input: InputMode.touch,
      lists: [
        ListEntry(
          title: fakeTitle(2, series: true),
          status: WatchStatus.planned,
          updatedAt: DateTime(2026),
        ),
      ],
    );
    final row = find.byType(FilmographyRow);
    await tester.ensureVisible(row);
    expect(
      find.descendant(
        of: row,
        matching: find.textContaining(
          WatchStatus.planned.label,
          findRichText: true,
        ),
      ),
      findsOneWidget,
    );
    await tester.longPress(find.text('Title 2'));
    await tester.pumpAndSettle();
    expect(find.byType(PreviewCard), findsOneWidget);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();

    await tester.tap(find.text('1 episode'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('The Guest'));
    await tester.pumpAndSettle();
    final opened = container.read(openRoutesProvider).last as TitleRoute;
    expect((opened.season, opened.episodeId), (4, 'tt500'));
  });

  testWidgets('a finger picks a dot before opening it, and undated work is '
      'counted apart', (tester) async {
    final container = await pump(
      tester,
      _People(_person(credits: [_credit(1), _credit(2, dated: false)])),
      input: InputMode.touch,
    );
    final strip = find.byType(CareerStrip);
    await tester.ensureVisible(strip);
    expect(
      find.descendant(
        of: strip,
        matching: find.textContaining(
          '1 without a year not shown',
          findRichText: true,
        ),
      ),
      findsOneWidget,
    );
    final box = tester.getRect(strip);
    await tester.tapAt(Offset(box.center.dx, box.top + 82));
    await tester.pumpAndSettle();
    expect(container.read(openRoutesProvider), isEmpty);
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(container.read(openRoutesProvider), hasLength(1));
  });

  testWidgets('arrow keys read a long biography', (tester) async {
    await pump(
      tester,
      _People(_person(bio: List.filled(80, 'A paragraph.').join('\n\n'))),
    );
    await tester.tap(find.text('Biography'));
    await tester.pumpAndSettle();
    final text = find.text('A paragraph.').last;
    final before = tester.getTopLeft(text).dy;
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(text).dy, lessThan(before));
  });

  testWidgets('photos open whole, a step apart', (tester) async {
    await pump(
      tester,
      _People(
        _person(
          images: const [
            ImdbImage(url: 'https://example.invalid/1.jpg'),
            ImdbImage(url: 'https://example.invalid/2.jpg'),
          ],
        ),
      ),
    );
    final first = find.bySemanticsLabel('Open photo 1');
    await tester.ensureVisible(first);
    await tester.tap(first);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('1 of 2'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('2 of 2'), findsOneWidget);
  });

  test('two parts in one title keep both characters and the wider years', () {
    ImdbFilmCredit part(String who, int episodes, (int, int?) years) =>
        ImdbFilmCredit(
          title: fakeTitle(1, series: true),
          categoryId: 'actor',
          category: 'Actor',
          characters: [who],
          episodeCount: episodes,
          episodeYears: years,
        );
    final one = CreditGroup.acting.of([
      part('Twin A', 3, (2001, 2002)),
      part('Twin B', 5, (2004, null)),
    ]).single;
    expect(one.characters, ['Twin A', 'Twin B']);
    expect(one.episodeCount, 5);
    expect(one.moreEpisodes, isTrue);
    expect(one.episodeYears, (2001, 2004));
  });
}
