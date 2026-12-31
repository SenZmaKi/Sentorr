import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/app/services.dart';
import 'package:sentorr/imdb/models.dart';
import 'package:sentorr/search/models.dart';
import 'package:sentorr/search/notifier.dart';
import 'package:sentorr/search/recent.dart';
import 'package:sentorr/shared/persistence/json_file_store.dart';
import 'package:sentorr/ui/components/app_shell.dart';
import 'package:sentorr/ui/components/buttons.dart';
import 'package:sentorr/ui/components/remote/remote.dart';
import 'package:sentorr/ui/pages/search/search_page.dart';
import 'package:sentorr/ui/shared/search_focus.dart';
import 'package:sentorr/ui/shared/title_route.dart';

import '../support/fake_imdb.dart';
import '../support/fake_lists.dart';
import '../support/tv.dart';

/// [count] titles in pages, each answer waiting for [gate] when set.
class _Catalogue extends FakeImdbRepository {
  _Catalogue({this.count = 9, super.suggestions});

  final int count;
  bool fail = false;
  Completer<void>? gate;

  @override
  Future<ImdbPage<ImdbTitle>> searchTitles(
    ImdbSearchFilters filters, {
    int limit = 20,
    String? cursor,
    bool refresh = false,
    CancelToken? cancelToken,
  }) async {
    await gate?.future;
    if (fail) throw const ImdbException('down');
    if (filters.term == 'zzz') return ImdbPage(items: const []);
    final start = int.parse(cursor ?? '0');
    final end = (start + limit).clamp(0, count);
    return ImdbPage(
      items: [for (var i = start + 1; i <= end; i++) fakeTitle(i)],
      nextCursor: end < count ? '$end' : null,
      total: count,
    );
  }
}

class _MemoryStore implements JsonFileStore {
  _MemoryStore(List<String> terms) : saved = {'terms': terms};
  Map<String, dynamic>? saved;

  @override
  Future<Map<String, dynamic>?> read() async => saved;
  @override
  Future<void> write(Map<String, dynamic> value) async => saved = value;
  @override
  Future<void> delete() async => saved = null;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _fieldLabel = 'Search movies, series and people';

/// The shell with Home's "See all" and Search in it, on Home.
Future<ProviderContainer> _pump(
  WidgetTester tester, {
  FakeImdbRepository? imdb,
  List<String> recent = const [],
  bool open = true,
}) async {
  final container = ProviderContainer(
    overrides: [
      ...watchListsOverrides(),
      imdbRepositoryProvider.overrideWithValue(imdb ?? _Catalogue()),
      recentSearchesStoreProvider.overrideWithValue(_MemoryStore(recent)),
    ],
  );
  addTearDown(container.dispose);
  await pumpTv(
    tester,
    AppShell(
      pages: {
        AppDestination.home: InitialFocus(
          child: SButton(
            label: 'See all',
            onPressed: () => _browse(container, 'Comedy'),
          ),
        ),
        AppDestination.search: const SearchPage(),
      },
      titlePage: (route) => InitialFocus(
        child: SButton(
          label: 'Page of ${route.title.title}',
          onPressed: () => _browse(container, 'Horror'),
        ),
      ),
      personPage: (route) => Text(route.person.name),
    ),
    container: container,
    page: false,
  );
  if (open) await _openFromRail(tester);
  return container;
}

void _browse(ProviderContainer container, String genre) {
  container
      .read(searchProvider.notifier)
      .update((_) => SearchQuery(genres: {genre}));
  container.read(appDestinationProvider.notifier).go(AppDestination.search);
}

Future<void> _openFromRail(WidgetTester tester) async {
  await press(tester, Remote.left);
  await press(tester, Remote.down);
  expect(focusedLabel(), 'Search');
  await press(tester, Remote.select);
}

/// Types [text] and presses the keyboard's search key.
Future<void> _search(WidgetTester tester, String text) async {
  await press(tester, Remote.select);
  expect(tester.testTextInput.isVisible, isTrue);
  await tester.enterText(find.byType(EditableText).first, text);
  await tester.testTextInput.receiveAction(TextInputAction.search);
  await settleTv(tester);
  // Past the pause before typing searches, which schedules no frame.
  await tester.pump(const Duration(milliseconds: 500));
  await settleTv(tester);
}

/// Presses [direction] until [label] has focus.
Future<void> _goTo(
  WidgetTester tester,
  LogicalKeyboardKey direction,
  String label,
) async {
  for (var i = 0; i < 15 && focusedLabel() != label; i++) {
    await press(tester, direction);
  }
  expect(focusedLabel(), label);
}

Matcher _title(int n) => startsWith('Title $n,');

void main() {
  setUpAll(loadTvFonts);

  testWidgets('the rail opens Search on its field, keyboard down', (
    tester,
  ) async {
    await _pump(tester);
    expect(focusedLabel(), _fieldLabel);
    expect(tester.testTextInput.isVisible, isFalse);
    expectFocusVisible();
    await press(tester, Remote.down);
    expect(focusedLabel(), startsWith('Sort by'));
    await press(tester, Remote.right);
    expect(focusedLabel(), 'Most popular first');
    await press(tester, Remote.down);
    expect(focusedLabel(), startsWith('Title '));
  });

  testWidgets('everything is in reach, with filters, people and recents', (
    tester,
  ) async {
    final container = await _pump(
      tester,
      recent: ['alien', 'dune'],
      imdb: _Catalogue(
        count: 6,
        suggestions: {
          'nolan': ImdbSuggestions(
            people: const [
              ImdbPersonMatch(
                ImdbPerson(id: 'nm1', name: 'Christopher Nolan'),
                knownFor: 'Producer',
              ),
            ],
            leadingPeople: 1,
          ),
        },
      ),
    );
    await expectRemoteReachesAll(tester);
    container.read(searchFocusProvider.notifier).request();
    await settleTv(tester);
    container
        .read(searchProvider.notifier)
        .update((q) => q.copyWith(term: 'nolan', genres: {'Drama', 'War'}));
    await settleTv(tester);
    await expectRemoteReachesAll(tester);
  });

  testWidgets('the search key goes to the first result', (tester) async {
    final imdb = _Catalogue();
    final container = await _pump(tester, imdb: imdb);
    imdb.gate = Completer();
    await _search(tester, 'dune');
    expect(focusedLabel(), _fieldLabel, reason: 'nothing to go to yet');
    expect(tester.testTextInput.isVisible, isFalse);
    imdb.gate!.complete();
    await settleTv(tester);
    expect(focusedLabel(), _title(1));
    expect(container.read(searchProvider).query.term, 'dune');
    expectFocusVisible();
  });

  testWidgets('the search key stays put with nothing found', (tester) async {
    await _pump(tester);
    await _search(tester, 'zzz');
    expect(find.text('No titles found'), findsOneWidget);
    expect(focusedLabel(), _fieldLabel);
  });

  testWidgets('results that come late leave the viewer where they went', (
    tester,
  ) async {
    final imdb = _Catalogue();
    await _pump(tester, imdb: imdb);
    imdb.gate = Completer();
    await _search(tester, 'dune');
    await press(tester, Remote.down);
    expect(focusedLabel(), startsWith('Sort by'));
    imdb.gate!.complete();
    await settleTv(tester);
    expect(focusedLabel(), startsWith('Sort by'));
  });

  testWidgets('clearing the text returns to the field', (tester) async {
    await _pump(tester);
    await _search(tester, 'dune');
    // Up from the results lands on whichever of the bar's controls is nearest.
    await press(tester, Remote.up, times: 2);
    if (focusedLabel() != 'Clear search') await press(tester, Remote.left);
    expect(focusedLabel(), 'Clear search');
    await press(tester, Remote.select);
    expect(focusedLabel(), _fieldLabel);
    await tester.pump(const Duration(seconds: 1)); // The pause before a search.
  });

  testWidgets('a recent search runs again and leads to its results', (
    tester,
  ) async {
    final container = await _pump(tester, recent: ['alien', 'dune']);
    await press(tester, Remote.down);
    expect(focusedLabel(), 'Search for alien');
    await press(tester, Remote.right);
    await press(tester, Remote.select);
    expect(container.read(searchProvider).query.term, 'dune');
    expect(focusedLabel(), _title(1));
  });

  testWidgets('a See all opens on its first result, time after time', (
    tester,
  ) async {
    final container = await _pump(tester, open: false);
    await press(tester, Remote.select);
    expect(focusedLabel(), _title(1));
    await press(tester, Remote.down);
    container.read(appDestinationProvider.notifier).go(AppDestination.home);
    await settleTv(tester);
    expect(focusedLabel(), 'See all');
    await press(tester, Remote.select);
    expect(focusedLabel(), _title(1));
    // The rail is for a search of one's own.
    container.read(appDestinationProvider.notifier).go(AppDestination.home);
    await settleTv(tester);
    await _openFromRail(tester);
    expect(focusedLabel(), _fieldLabel);
  });

  testWidgets('a held Down pages on, and Back returns to the tile', (
    tester,
  ) async {
    final container = await _pump(tester, imdb: _Catalogue(count: 200));
    await press(tester, Remote.down, times: 2);
    await press(tester, Remote.down, times: 25, hold: true);
    // The first row, then 25 down, four across, give or take the end of
    // what had loaded.
    expectFocusVisible();
    expect(
      container.read(searchProvider).results.items.length,
      greaterThan(60),
    );
    final there = focusedLabel();
    expect(there, startsWith('Title '));
    expect(int.parse(there!.split(RegExp('[ ,]'))[1]), greaterThan(60));

    await press(tester, Remote.select);
    expect(focusedLabel(), startsWith('Page of'));
    container.read(openRoutesProvider.notifier).back();
    await settleTv(tester);
    expect(focusedLabel(), there);
    expectFocusVisible();
  });

  testWidgets('a genre chosen on a title page opens its first result', (
    tester,
  ) async {
    final container = await _pump(tester);
    await press(tester, Remote.down, times: 3);
    await press(tester, Remote.select);
    expect(focusedLabel(), startsWith('Page of'));
    await press(tester, Remote.select);
    expect(container.read(searchProvider).query.genres, {'Horror'});
    expect(focusedLabel(), _title(1));
    expectFocusVisible();
  });

  testWidgets('the last row is shown whole', (tester) async {
    await _pump(tester, imdb: _Catalogue(count: 30));
    await press(tester, Remote.down, times: 12);
    expectFocusVisible();
    expect(focusedLabel(), startsWith('Title '));
    final name = focusedLabel()!.split(',').first;
    expect(tester.getRect(find.text(name)).bottom, lessThan(540 * .95));
  });

  testWidgets('filters open over the page and take no typing', (tester) async {
    final container = await _pump(tester);
    final results = tester.getTopLeft(find.byType(CustomScrollView));
    await press(tester, Remote.right);
    expect(focusedLabel(), 'Filters');
    await press(tester, Remote.select);
    expect(tester.getTopLeft(find.byType(CustomScrollView)), results);
    expect(focusedLabel(), 'Genre: Any');
    await expectRemoteReachesAll(tester);

    await _goTo(tester, Remote.down, 'Done');
    await press(tester, Remote.up);
    await _goTo(tester, Remote.left, 'Minimum runtime in minutes: Any');
    await _goTo(tester, Remote.up, 'Minimum rating: Any');
    await press(tester, Remote.select);
    expect(focusedLabel(), 'Any');
    await press(tester, Remote.down, times: 5);
    await press(tester, Remote.select);
    expect(focusedLabel(), 'Minimum rating: 7');
    expect(container.read(searchProvider).query.rating.min, 7);
    await press(tester, Remote.right);
    await press(tester, Remote.select);
    expect(find.text('6'), findsNothing, reason: 'less than the minimum');
    expect(find.text('8'), findsOneWidget);
  });

  testWidgets('removing filter chips moves on to what is left', (tester) async {
    final container = await _pump(tester);
    container
        .read(searchProvider.notifier)
        .update((q) => q.copyWith(genres: {'Drama', 'War', 'Crime'}));
    await settleTv(tester);
    await press(tester, Remote.down);
    await press(tester, Remote.right);
    expect(focusedLabel(), 'Remove War');
    await press(tester, Remote.select);
    expect(focusedLabel(), 'Remove Crime');
    await press(tester, Remote.select);
    expect(focusedLabel(), 'Remove Drama');
    await press(tester, Remote.select);
    expect(container.read(searchProvider).query.filterCount, 0);
    expect(focusedLabel(), _fieldLabel);
  });

  testWidgets('no matches offers clearing the filters', (tester) async {
    final container = await _pump(tester);
    container
        .read(searchProvider.notifier)
        .update((q) => q.copyWith(term: 'zzz', genres: {'Drama'}));
    await settleTv(tester);
    await press(tester, Remote.down, times: 3);
    expect(focusedLabel(), 'Clear filters');
    await press(tester, Remote.select);
    expect(focusedLabel(), _fieldLabel);
  });

  testWidgets('a failed search is tried again and leads to its results', (
    tester,
  ) async {
    final imdb = _Catalogue()..fail = true;
    await _pump(tester, imdb: imdb);
    expect(focusedLabel(), _fieldLabel);
    await expectRemoteReachesAll(tester);
    await _goTo(tester, Remote.down, 'Try again');
    imdb.fail = false;
    await press(tester, Remote.select);
    expect(focusedLabel(), _title(1));
  });

  testWidgets('a page that fails is tried again from the last row', (
    tester,
  ) async {
    final imdb = _Catalogue(count: 60);
    final container = await _pump(tester, imdb: imdb);
    imdb.fail = true;
    await _goTo(tester, Remote.down, 'Try again');
    expectFocusVisible();
    imdb.fail = false;
    await press(tester, Remote.select);
    expect(container.read(searchProvider).results.items, hasLength(60));
    expect(focusedLabel(), startsWith('Title '));
    final from = focusedLabel();
    await press(tester, Remote.down);
    expect(focusedLabel(), isNot(from));
    expectFocusVisible();
  });

  testWidgets('the field has focus while the first search loads', (
    tester,
  ) async {
    final imdb = _Catalogue()..gate = Completer();
    await _pump(tester, imdb: imdb);
    expect(focusedLabel(), _fieldLabel);
    await expectRemoteReachesAll(tester);
    final there = focusedLabel();
    imdb.gate!.complete();
    await settleTv(tester);
    expect(focusedLabel(), there);
  });

  testWidgets('typing on keeps the keyboard when results come', (tester) async {
    final imdb = _Catalogue();
    await _pump(tester, imdb: imdb);
    imdb.gate = Completer();
    await _search(tester, 'dune');
    await press(tester, Remote.select);
    await tester.enterText(find.byType(EditableText).first, 'dune p');
    imdb.gate!.complete();
    await settleTv(tester);
    expect(focusedLabel(), _fieldLabel);
    expect(tester.testTextInput.isVisible, isTrue);
    await tester.pump(const Duration(seconds: 1)); // The pause before a search.
  });
}
