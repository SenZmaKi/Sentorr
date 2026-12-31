import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/ui/shared/layout/adaptive.dart';
import 'package:sentorr/ui/components/cards/preview_card.dart';
import 'package:sentorr/app/services.dart';
import 'package:sentorr/imdb/models.dart';
import 'package:sentorr/player/launch.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/player/queue_builder.dart';
import 'package:sentorr/player/session.dart';
import 'package:sentorr/settings/models.dart';
import 'package:sentorr/shared/net/online.dart';
import 'package:sentorr/ui/components/buttons.dart';
import 'package:sentorr/ui/components/cards/episode_row.dart';
import 'package:sentorr/ui/components/chips.dart';
import 'package:sentorr/ui/components/download_button.dart';
import 'package:sentorr/ui/pages/title/cast_column.dart';
import 'package:sentorr/ui/pages/title/title_page.dart';
import 'package:sentorr/ui/shared/player_view.dart';
import 'package:sentorr/ui/shared/theme/theme.dart';
import 'package:sentorr/ui/shared/title_route.dart';
import 'package:sentorr/watching/models.dart';

import '../support/fake_following.dart';
import '../support/fake_history.dart';
import '../support/fake_imdb.dart';
import '../support/fake_library.dart';
import '../support/fake_lists.dart';
import '../support/fake_sync.dart';

ImdbEpisode _episode(int season, int? n, {ImdbDate? date, String? id}) =>
    ImdbEpisode(
      title: ImdbTitle(id: id ?? 'tt9$season$n', title: 'Episode $season-$n'),
      seasonNumber: season,
      episodeNumber: n,
      releaseDate: date ?? const ImdbDate(year: 2024, month: 3, day: 4),
    );

ImdbCredit _person(int n, {String kind = 'Cast', String role = 'Actor'}) =>
    ImdbCredit(
      person: ImdbPerson(id: 'nm$n', name: 'Person $n'),
      kind: kind,
      categoryId: role.toLowerCase(),
      category: role,
    );

class _Imdb extends FakeImdbRepository {
  _Imdb({
    super.seasons,
    super.episodes,
    this.releaseDate,
    this.cast = const [],
    this.moreCast = const [],
    this.directors = const [],
    this.linked,
  });

  final ImdbDate? releaseDate;
  final List<ImdbCredit> cast, moreCast, directors;

  /// What looking up a single episode finds.
  final ImdbEpisode? linked;
  bool detailsFail = false, reviewsFail = false, spoilersOnly = false;

  @override
  Future<ImdbTitleDetails> getTitleDetails(
    String id, {
    int previewLimit = 10,
    bool refresh = false,
    CancelToken? cancelToken,
  }) async {
    if (detailsFail) throw const ImdbException('down');
    final d = await super.getTitleDetails(id);
    return ImdbTitleDetails(
      title: d.title,
      releaseDate: releaseDate,
      credits: ImdbPage(
        items: cast,
        nextCursor: moreCast.isEmpty ? null : 'more',
        total: cast.length + moreCast.length,
      ),
      principalCredits: directors,
      recommendations: d.recommendations,
      images: d.images,
      seasons: d.seasons,
    );
  }

  @override
  Future<ImdbPage<ImdbCredit>> getCredits(
    String id, {
    int limit = 20,
    String? cursor,
    bool refresh = false,
    CancelToken? cancelToken,
  }) async => ImdbPage(items: moreCast, total: cast.length + moreCast.length);

  @override
  Future<ImdbEpisode> getEpisode(
    String id, {
    bool refresh = false,
    CancelToken? cancelToken,
  }) async => linked ?? (throw const ImdbException('gone'));

  @override
  Future<ImdbPage<ImdbReview>> getReviews(
    String id, {
    int limit = 20,
    String? cursor,
    bool hideSpoilers = true,
    bool refresh = false,
    CancelToken? cancelToken,
  }) {
    if (reviewsFail) throw const ImdbException('down');
    if (spoilersOnly && hideSpoilers) {
      return Future.value(ImdbPage(items: const []));
    }
    return super.getReviews(id, hideSpoilers: hideSpoilers);
  }
}

class _Offline extends OnlineNotifier {
  @override
  bool build() => false;
}

void main() {
  final series = fakeTitle(2, series: true);
  final movie = fakeTitle(1);

  Future<ProviderContainer> pump(
    WidgetTester tester,
    _Imdb imdb,
    TitleRoute route, {
    Size size = const Size(1200, 900),
    List<WatchEntry> history = const [],
    bool offline = false,
    InputMode input = InputMode.pointer,
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(
      overrides: [
        initialSettingsProvider.overrideWithValue(const AppSettings()),
        ...watchListsOverrides(),
        ...followedSeriesOverrides(),
        ...syncOverrides(),
        ...libraryOverrides(),
        ...watchHistoryOverrides(history),
        imdbRepositoryProvider.overrideWithValue(imdb),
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
            home: Scaffold(body: TitlePage(route: route)),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return container;
  }

  final page = find
      .descendant(of: find.byType(TitlePage), matching: find.byType(Scrollable))
      .first;

  testWidgets('Episodes reaches a section not laid out yet', (tester) async {
    await pump(
      tester,
      _Imdb(
        seasons: {
          'tt2': [1],
        },
        episodes: {
          'tt2/1': [_episode(1, 1)],
        },
        cast: [_person(1)],
      ),
      TitleRoute(series),
      size: const Size(700, 380),
    );
    expect(find.byType(EpisodeRow), findsNothing);
    await tester.tap(find.widgetWithText(SButton, 'Episodes'));
    await tester.pumpAndSettle();
    expect(find.byType(EpisodeRow).hitTestable(), findsOneWidget);
  });

  testWidgets('opens on the first season, with specials last and named', (
    tester,
  ) async {
    await pump(
      tester,
      _Imdb(
        seasons: {
          'tt2': [0, 1],
        },
        episodes: {
          'tt2/0': [_episode(0, 1)],
          'tt2/1': [_episode(1, 1)],
        },
      ),
      TitleRoute(series),
    );
    await tester.scrollUntilVisible(
      find.text('Episode 1-1'),
      200,
      scrollable: page,
    );
    expect(tester.widget<SChip>(find.byType(SChip).first).label, 'Season 1');
    await tester.ensureVisible(find.text('Specials'));
    await tester.tap(find.text('Specials'));
    await tester.pumpAndSettle();
    expect(find.text('Episode 0-1'), findsOneWidget);
    // Out of sight and back, the season stays chosen.
    await tester.drag(page, const Offset(0, -5000));
    await tester.pumpAndSettle();
    await tester.drag(page, const Offset(0, 5000));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Episode 0-1'),
      200,
      scrollable: page,
    );
  });

  testWidgets('a link follows an episode to the season it moved to, and says '
      'when it is nowhere', (tester) async {
    _Imdb imdb({ImdbEpisode? linked}) => _Imdb(
      seasons: {
        'tt2': [1, 2],
      },
      episodes: {
        'tt2/1': [_episode(1, 1)],
        'tt2/2': [_episode(2, 1, id: 'tt77')],
      },
      linked: linked,
    );
    await pump(
      tester,
      imdb(linked: _episode(2, 1, id: 'tt77')),
      TitleRoute(series, season: 1, episodeId: 'tt77'),
    );
    expect(find.text('Episode 2-1'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    final container = await pump(
      tester,
      imdb(),
      TitleRoute(series, season: 1, episodeId: 'tt88'),
    );
    await tester.scrollUntilVisible(
      find.text('Episode 1-1'),
      200,
      scrollable: page,
    );
    expect(find.text('That episode isn’t listed in season 1.'), findsOne);
    // The lookup is still being tried again.
    await tester.pumpWidget(const SizedBox());
    container.dispose();
  });

  testWidgets('an episode without a number offers no search, and a season '
      'without dates says why it has no group actions', (tester) async {
    final container = await pump(
      tester,
      _Imdb(
        seasons: {
          'tt2': [1],
        },
        episodes: {
          'tt2/1': [
            _episode(1, 1, date: const ImdbDate()),
            _episode(1, null, date: const ImdbDate()),
          ],
        },
      ),
      TitleRoute(series),
    );
    await tester.scrollUntilVisible(
      find.text('Episode 1-null'),
      200,
      scrollable: page,
    );
    expect(find.byType(DownloadButton), findsOneWidget);
    expect(find.textContaining("doesn't date these episodes"), findsOneWidget);
    await tester.tap(find.text('Episode 1-null'));
    await tester.pump();
    expect(container.read(playbackLaunchProvider), isNull);
  });

  testWidgets('rows show what is left of a started episode, and the one '
      'playing leads back to its player', (tester) async {
    final first = _episode(1, 1), second = _episode(1, 2);
    final container = await pump(
      tester,
      _Imdb(
        seasons: {
          'tt2': [1],
        },
        episodes: {
          'tt2/1': [first, second],
        },
      ),
      TitleRoute(series),
      history: [
        WatchEntry(
          title: second.title,
          series: series,
          season: 1,
          episode: 2,
          position: const Duration(minutes: 10),
          duration: const Duration(minutes: 40),
          updatedAt: DateTime(2026, 5),
        ),
      ],
    );
    final item = PlaybackItem.episode(series, first, season: 1);
    container
        .read(playerSessionProvider.notifier)
        .play(
          PlayEpisode(series, first, season: 1),
          queue: PlayQueue(items: [item], index: 0, kind: QueueKind.episodes),
        );
    container.read(playerViewProvider.notifier).minimize();
    await tester.pumpAndSettle();
    expect(find.text('Back to player'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Episode 1-2'),
      200,
      scrollable: page,
    );
    expect(find.textContaining('30m left', findRichText: true), findsOneWidget);
    expect(find.text('Now playing'), findsOneWidget);
    await tester.tap(find.text('Episode 1-1'));
    await tester.pump();
    expect(container.read(playbackLaunchProvider), isNull);
    expect(container.read(playerViewProvider), PlayerView.full);
  });

  testWidgets('a film not out yet names its date instead of Play and '
      'Download', (tester) async {
    await pump(
      tester,
      _Imdb(releaseDate: const ImdbDate(year: 2999, month: 5, day: 2)),
      TitleRoute(movie),
    );
    expect(find.text('Search anyway'), findsOneWidget);
    expect(find.text('Coming May 2, 2999'), findsOneWidget);
    expect(find.text('Play'), findsNothing);
    expect(find.byType(DownloadButton), findsNothing);
  });

  testWidgets('a film keeps its download button without details', (
    tester,
  ) async {
    await pump(
      tester,
      _Imdb()..detailsFail = true,
      TitleRoute(movie),
      offline: true,
    );
    expect(find.byType(DownloadButton), findsOneWidget);
  });

  testWidgets('the whole synopsis and key people are a step away', (
    tester,
  ) async {
    final container = await pump(
      tester,
      _Imdb(
        directors: [_person(7, kind: 'Crew', role: 'Director')],
      ),
      TitleRoute(movie),
    );
    await tester.tap(find.text('More about this title'));
    await tester.pumpAndSettle();
    expect(find.text('Close'), findsOneWidget);
    await tester.tap(find.text('Person 7').last);
    await tester.pumpAndSettle();
    expect(find.text('Close'), findsNothing);
    final route = container.read(openRoutesProvider).last as PersonRoute;
    expect(route.person.id, 'nm7');
    expect(route.categoryId, 'director');
  });

  testWidgets('the cast beside a series goes on past its first page', (
    tester,
  ) async {
    await pump(
      tester,
      _Imdb(
        seasons: {
          'tt2': [1],
        },
        episodes: {
          'tt2/1': [_episode(1, 1)],
        },
        cast: [for (var n = 1; n <= 20; n++) _person(n)],
        moreCast: [for (var n = 21; n <= 25; n++) _person(n)],
      ),
      TitleRoute(series),
      size: const Size(1600, 2400),
    );
    final column = find.byType(CastColumn);
    Finder inCast(Finder f) => find.descendant(of: column, matching: f);
    expect(inCast(find.text('20 of 25')), findsOneWidget);
    await tester.ensureVisible(inCast(find.text('Show more')));
    await tester.tap(inCast(find.text('Show more')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(inCast(find.text('Show more')));
    await tester.tap(inCast(find.text('Show more')));
    await tester.pumpAndSettle();
    expect(inCast(find.text('Person 25')), findsOneWidget);
    expect(inCast(find.text('25')), findsOneWidget);
  });

  testWidgets('reviews that fail or all hold spoilers say so', (tester) async {
    final imdb = _Imdb()..reviewsFail = true;
    await pump(tester, imdb, TitleRoute(movie), size: const Size(1200, 2000));
    expect(find.text("Couldn't load reviews."), findsOneWidget);
    imdb
      ..reviewsFail = false
      ..spoilersOnly = true;
    await tester.ensureVisible(find.text('Try again'));
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('Every review here gives away the plot.'), findsOneWidget);
    await tester.ensureVisible(find.text('Show spoilers'));
    await tester.tap(find.text('Show spoilers'));
    await tester.pumpAndSettle();
    expect(find.text('The twist is everything.'), findsOneWidget);
  });

  testWidgets('on touch a held episode is selected, and its preview is one '
      'of the actions', (tester) async {
    await pump(
      tester,
      _Imdb(
        seasons: {
          'tt2': [1],
        },
        episodes: {
          'tt2/1': [_episode(1, 1), _episode(1, 2)],
        },
      ),
      TitleRoute(series),
      input: InputMode.touch,
    );
    await tester.scrollUntilVisible(
      find.text('Episode 1-2'),
      200,
      scrollable: page,
    );
    await tester.longPress(find.text('Episode 1-1'));
    await tester.pumpAndSettle();
    expect(find.text('1 selected'), findsOneWidget);
    expect(find.byType(PreviewCard), findsNothing);
    final details = find.text('Details').evaluate().isEmpty
        ? find.byTooltip('Details')
        : find.text('Details');
    await tester.tap(details);
    await tester.pumpAndSettle();
    expect(find.byType(PreviewCard), findsOneWidget);
  });
}
