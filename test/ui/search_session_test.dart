import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/app/services.dart';
import 'package:sentorr/imdb/models.dart';
import 'package:sentorr/search/notifier.dart';
import 'package:sentorr/search/recent.dart';
import 'package:sentorr/shared/persistence/json_file_store.dart';
import 'package:sentorr/ui/components/app_shell.dart';
import 'package:sentorr/ui/components/cards/poster_card.dart';
import 'package:sentorr/ui/pages/search/search_page.dart';
import 'package:sentorr/ui/shared/layout/adaptive.dart';
import 'package:sentorr/ui/shared/theme/theme.dart';
import 'package:sentorr/ui/shared/title_route.dart';

import '../support/fake_imdb.dart';
import '../support/fake_lists.dart';

const _desktop = Size(1440, 1000);
const _phone = Size(390, 844);

/// Pages of 30 titles that never run out, unless told to [fail].
class _Catalogue extends FakeImdbRepository {
  bool fail = false;
  final terms = <String>[];

  @override
  Future<ImdbPage<ImdbTitle>> searchTitles(
    ImdbSearchFilters filters, {
    int limit = 20,
    String? cursor,
    bool refresh = false,
    CancelToken? cancelToken,
  }) async {
    if (fail) throw const ImdbException('down');
    terms.add(filters.term);
    final start = int.parse(cursor ?? '0');
    return ImdbPage(
      items: [for (var i = 1; i <= limit; i++) fakeTitle(start + i)],
      nextCursor: '${start + limit}',
      total: 1000,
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

Future<ProviderContainer> _pump(
  WidgetTester tester, {
  Size size = _desktop,
  InputMode input = InputMode.pointer,
  FakeImdbRepository? imdb,
  List<String> recent = const [],
  bool open = true,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final container = ProviderContainer(
    overrides: [
      ...watchListsOverrides(),
      imdbRepositoryProvider.overrideWithValue(imdb ?? _Catalogue()),
      recentSearchesStoreProvider.overrideWithValue(_MemoryStore(recent)),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: buildSentorrTheme(Brightness.dark),
        builder: (_, child) => AdaptiveScope(input: input, child: child!),
        home: AppShell(
          pages: const {AppDestination.search: SearchPage()},
          titlePage: (route) => Center(child: Text(route.title.title)),
          personPage: (route) => Center(child: Text(route.person.name)),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  if (open) await _open(tester, container);
  return container;
}

Future<void> _open(WidgetTester tester, ProviderContainer container) async {
  container.read(appDestinationProvider.notifier).go(AppDestination.search);
  await tester.pumpAndSettle();
}

final _field = find.descendant(
  of: find.byType(SearchPage),
  matching: find.byType(EditableText),
);

EditableText _editable(WidgetTester tester) =>
    tester.widget<EditableText>(_field.first);

ScrollPosition _results(WidgetTester tester) => tester
    .widget<CustomScrollView>(
      find.descendant(
        of: find.byType(SearchPage),
        matching: find.byType(CustomScrollView),
      ),
    )
    .controller!
    .position;

Future<void> _type(WidgetTester tester, String text) async {
  await tester.enterText(_field.first, text);
  await tester.pump(SearchNotifier.termDelay);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('the field takes focus the first time Search opens', (
    tester,
  ) async {
    await _pump(tester);
    expect(_editable(tester).focusNode.hasFocus, isTrue);
  });

  testWidgets('a new search starts at the top of its results', (tester) async {
    await _pump(tester, size: _phone, input: InputMode.touch);
    _results(tester).jumpTo(1500);
    await tester.pumpAndSettle();
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 200));
    await tester.pumpAndSettle();
    await _type(tester, 'dune');
    expect(_results(tester).pixels, 0);
  });

  testWidgets('scrolling the results puts the touch keyboard away', (
    tester,
  ) async {
    await _pump(tester, size: _phone, input: InputMode.touch);
    await _type(tester, 'dune');
    expect(_editable(tester).focusNode.hasFocus, isTrue);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -200));
    await tester.pumpAndSettle();
    expect(
      FocusManager.instance.primaryFocus?.context
          ?.findAncestorWidgetOfExactType<EditableText>(),
      isNull,
    );
  });

  testWidgets('Down leaves the field for the page beneath', (tester) async {
    await _pump(tester, input: InputMode.remote);
    await tester.tap(_field.first);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(_editable(tester).focusNode.hasFocus, isFalse);
  });

  testWidgets('Back from a result returns focus to it', (tester) async {
    final container = await _pump(tester);
    final poster = find.byType(PosterCard).at(2);
    final node = Focus.of(
      tester.element(
        find.descendant(of: poster, matching: find.byType(AspectRatio)).first,
      ),
    )..requestFocus();
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(container.read(openRoutesProvider), hasLength(1));
    container.read(openRoutesProvider.notifier).back();
    await tester.pumpAndSettle();
    expect(node.hasFocus, isTrue);
  });

  testWidgets('a failed search counts no titles', (tester) async {
    await _pump(tester, imdb: _Catalogue()..fail = true);
    expect(find.textContaining("Couldn't search"), findsOneWidget);
    expect(find.textContaining('0 titles', findRichText: true), findsNothing);
  });

  testWidgets('a year still being typed is not applied', (tester) async {
    final container = await _pump(tester);
    await tester.tap(find.text('Filters'));
    await tester.pumpAndSettle();
    final years = find.descendant(
      of: find.bySemanticsLabel('Minimum year'),
      matching: find.byType(EditableText),
    );
    await tester.enterText(years, '19');
    await tester.pump(const Duration(seconds: 1));
    expect(container.read(searchProvider).query.years.isOpen, isTrue);
  });

  for (final (name, size, close) in [
    ('sheet', _phone, 'Done'),
    ('panel', _desktop, 'Filters'),
  ]) {
    testWidgets('closing the filter $name keeps what was just typed', (
      tester,
    ) async {
      final container = await _pump(tester, size: size);
      await tester.tap(
        size == _phone ? find.byTooltip('Filters') : find.text('Filters'),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(
          of: find.bySemanticsLabel('Minimum year'),
          matching: find.byType(EditableText),
        ),
        '1999',
      );
      await tester.tap(find.text(close));
      await tester.pumpAndSettle();
      expect(container.read(searchProvider).query.years.min, 1999);
    });
  }

  testWidgets('a shortcut opens Search with the last text selected', (
    tester,
  ) async {
    final container = await _pump(tester);
    await _type(tester, 'dune');
    container.read(appDestinationProvider.notifier).go(AppDestination.home);
    await tester.pumpAndSettle();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
    expect(container.read(appDestinationProvider), AppDestination.search);
    expect(_editable(tester).focusNode.hasFocus, isTrue);
    expect(
      _editable(tester).controller.selection,
      const TextSelection(baseOffset: 0, extentOffset: 4),
    );
  });

  testWidgets('pressing Search again returns to the field', (tester) async {
    final container = await _pump(tester, size: _phone, input: InputMode.touch);
    expect(_editable(tester).focusNode.hasFocus, isFalse);
    _results(tester).jumpTo(1500);
    await tester.pumpAndSettle();
    await _open(tester, container);
    expect(_results(tester).pixels, 0);
    expect(_editable(tester).focusNode.hasFocus, isTrue);
  });

  testWidgets('a person the name fits opens their page', (tester) async {
    final container = await _pump(
      tester,
      imdb: FakeImdbRepository(
        suggestions: {
          'nolan': ImdbSuggestions(
            people: const [
              ImdbPersonMatch(
                ImdbPerson(id: 'nm0634240', name: 'Christopher Nolan'),
                knownFor: 'Producer, Tenet (2020)',
              ),
            ],
            leadingPeople: 1,
          ),
        },
      ),
    );
    await _type(tester, 'nolan');
    await tester.tap(find.text('Christopher Nolan'));
    await tester.pumpAndSettle();
    expect(container.read(openRoutesProvider).single, isA<PersonRoute>());
    expect(container.read(recentSearchesProvider), ['nolan']);
  });

  testWidgets('recent searches run again and can be cleared', (tester) async {
    final container = await _pump(tester, recent: ['dune', 'alien']);
    await tester.tap(find.text('alien'));
    await tester.pumpAndSettle();
    expect(container.read(searchProvider).query.term, 'alien');
    expect(find.text('Clear recent'), findsNothing);
    await tester.tap(find.byTooltip('Clear search'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear recent'));
    await tester.pumpAndSettle();
    expect(container.read(recentSearchesProvider), isEmpty);
    expect(find.text('dune'), findsNothing);
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('a narrow phone fits the page at ${scale}x text', (
      tester,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await _pump(
        tester,
        size: const Size(320, 640),
        input: InputMode.touch,
        recent: ['the lord of the rings the return of the king', 'dune'],
      );
      expect(tester.takeException(), isNull);
    });
  }
}
