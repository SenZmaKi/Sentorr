import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/app/services.dart';
import 'package:sentorr/imdb/models.dart';
import 'package:sentorr/settings/models.dart';
import 'package:sentorr/ui/components/app_shell.dart';
import 'package:sentorr/ui/components/remote/remote.dart';
import 'package:sentorr/ui/pages/person/person_page.dart';
import 'package:sentorr/ui/pages/title/title_page.dart';
import 'package:sentorr/ui/shared/title_route.dart';
import 'package:sentorr/watching/models.dart';

import '../support/fake_following.dart';
import '../support/fake_history.dart';
import '../support/fake_imdb.dart';
import '../support/fake_library.dart';
import '../support/fake_lists.dart';
import '../support/fake_sync.dart';
import '../support/tv.dart';

const ada = ImdbPerson(id: 'nm1', name: 'Ada');
const plot =
    'A long synopsis that goes on for several lines, so that the hero has to '
    'cut it short to keep its actions and the row beneath it in view on a '
    'television, whatever else there is to say about the title in question.';

ImdbTitle tvTitle(int n, {bool series = false}) => ImdbTitle(
  id: 'tt$n',
  title: 'Title $n',
  typeId: series ? 'tvSeries' : 'movie',
  canHaveEpisodes: series,
  releaseYear: 2020,
  rating: 7.5,
  voteCount: 12000,
  runtimeSeconds: 5400,
  genres: const ['Drama', 'Comedy'],
  plot: plot,
);

ImdbEpisode tvEpisode(int season, int n) => ImdbEpisode(
  title: ImdbTitle(id: 'tt9$season$n', title: 'Episode $season-$n'),
  seasonNumber: season,
  episodeNumber: n,
  releaseDate: const ImdbDate(year: 2024, month: 3, day: 4),
);

ImdbCredit tvCredit(int n, {String role = 'Actor'}) => ImdbCredit(
  person: ImdbPerson(id: 'nm$n', name: n == 1 ? 'Ada' : 'Person $n'),
  kind: 'Cast',
  categoryId: role.toLowerCase(),
  category: role,
);

/// Titles 1 to 3 are movies and 4 a series; nm1 is Ada, in all of them.
class TvImdb extends FakeImdbRepository {
  TvImdb({
    super.seasons,
    super.episodes,
    this.cast = 3,
    this.person,
    this.morePhotos = const [],
  }) : super(
         trending: [
           for (var i = 1; i <= 3; i++) tvTitle(i),
           tvTitle(4, series: true),
         ],
       );

  final int cast;
  final ImdbPersonDetails? person;
  final List<ImdbImage> morePhotos;

  /// Requests for details wait for it.
  Completer<void>? hold;
  bool fail = false;

  Future<void> _answer() async {
    await hold?.future;
    if (fail) throw const ImdbException('down');
  }

  @override
  Future<ImdbTitleDetails> getTitleDetails(
    String id, {
    int previewLimit = 10,
    bool refresh = false,
    CancelToken? cancelToken,
  }) async {
    await _answer();
    final d = await super.getTitleDetails(id);
    return ImdbTitleDetails(
      title: d.title,
      credits: ImdbPage(items: [for (var i = 1; i <= cast; i++) tvCredit(i)]),
      principalCredits: [tvCredit(8, role: 'Director')],
      recommendations: d.recommendations,
      images: d.images,
      seasons: d.seasons,
    );
  }

  @override
  Future<ImdbPersonDetails> getPerson(
    String id, {
    int photoLimit = 20,
    bool refresh = false,
    CancelToken? cancelToken,
  }) async {
    await _answer();
    return person ?? tvPerson();
  }

  @override
  Future<ImdbPage<ImdbImage>> getPersonImages(
    String id, {
    int limit = 20,
    String? cursor,
    bool refresh = false,
    CancelToken? cancelToken,
  }) async => ImdbPage(items: morePhotos);

  @override
  Future<ImdbPage<ImdbEpisode>> getPersonEpisodes(
    String id,
    String seriesId,
    List<String> categories, {
    CancelToken? cancelToken,
  }) async => ImdbPage(items: [tvEpisode(1, 1), tvEpisode(1, 2)], total: 2);
}

ImdbImage photo(int n) => ImdbImage(url: 'https://example.com/$n.jpg');

ImdbFilmCredit film(int n, {String category = 'actor', int? episodes}) =>
    ImdbFilmCredit(
      title: ImdbTitle(
        id: 'tt$n',
        title: 'Title $n',
        typeId: episodes == null ? 'movie' : 'tvSeries',
        canHaveEpisodes: episodes != null,
        releaseYear: 2000 + n % 20,
        rating: 7,
      ),
      categoryId: category,
      category: category,
      episodeCount: episodes,
    );

ImdbPersonDetails tvPerson({
  List<ImdbFilmCredit>? credits,
  int photos = 2,
  String? photosCursor,
}) => ImdbPersonDetails(
  id: 'nm1',
  name: 'Ada',
  bio: [for (var i = 0; i < 40; i++) 'Paragraph $i of her life.'].join('\n\n'),
  birthDate: const ImdbDate(year: 1980, month: 5, day: 2),
  birthPlace: 'Lisbon, Portugal',
  professions: const ['Actress'],
  knownFor: [ImdbKnownFor(title: tvTitle(3))],
  credits:
      credits ?? [film(1), film(4, episodes: 2), film(2, category: 'producer')],
  images: [for (var i = 1; i <= photos; i++) photo(i)],
  imagesCursor: photosCursor,
  trivia: const ['Learned to fence.', 'Paints on Sundays.'],
  quotes: const ['Every part is a new life.'],
);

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

/// Opens [route] in the whole app shell, as on a television.
Future<ProviderContainer> openTv(
  WidgetTester tester,
  TvImdb imdb,
  OpenRoute route, {
  List<WatchEntry> history = const [],
  List<Override> overrides = const [],
  bool reduceMotion = true,
}) async {
  final container = ProviderContainer(
    overrides: [
      initialSettingsProvider.overrideWithValue(const AppSettings()),
      ...watchListsOverrides(),
      ...followedSeriesOverrides(),
      ...syncOverrides(),
      ...libraryOverrides(),
      ...watchHistoryOverrides(history),
      imdbRepositoryProvider.overrideWithValue(imdb),
      imageCacheProvider.overrideWithValue(_NoImages()),
      ...overrides,
    ],
  );
  addTearDown(container.dispose);
  await pumpTv(
    tester,
    AppShell(
      pages: {
        AppDestination.home: Center(
          child: InitialFocus(
            child: TextButton(onPressed: () {}, child: const Text('Home row')),
          ),
        ),
      },
      titlePage: (route) => TitlePage(route: route),
      personPage: (route) => PersonPage(route: route),
    ),
    container: container,
    page: false,
    reduceMotion: reduceMotion,
  );
  final routes = container.read(openRoutesProvider.notifier);
  switch (route) {
    case TitleRoute():
      routes.open(
        route.title,
        season: route.season,
        episodeId: route.episodeId,
        section: route.section,
      );
    case PersonRoute():
      routes.openPerson(route.person, categoryId: route.categoryId);
  }
  await settleTv(tester);
  await settleTv(tester);
  return container;
}

/// The remote's Back.
Future<void> goBack(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await settleTv(tester);
  await settleTv(tester);
}

/// Presses [key] until [label] is focused.
Future<int> pressUntil(
  WidgetTester tester,
  LogicalKeyboardKey key,
  Pattern label, {
  int most = 30,
}) async {
  final seen = <String?>[focusedLabel()];
  for (var i = 0; i < most; i++) {
    if (focusedLabel()?.contains(label) ?? false) return i;
    await press(tester, key);
    seen.add(focusedLabel());
  }
  if (focusedLabel()?.contains(label) ?? false) return most;
  fail('never reached $label: $seen');
}
