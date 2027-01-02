import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/app/services.dart';
import 'package:sentorr/imdb/models.dart';
import 'package:sentorr/lists/models.dart';
import 'package:sentorr/lists/notifier.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/settings/models.dart';
import 'package:sentorr/ui/components/app_shell.dart';
import 'package:sentorr/ui/pages/lists/list_filter.dart';
import 'package:sentorr/ui/pages/lists/list_sections.dart';
import 'package:sentorr/ui/pages/lists/lists_page.dart';
import 'package:sentorr/watching/models.dart';

import '../support/fake_collections.dart';
import '../support/fake_following.dart';
import '../support/fake_history.dart';
import '../support/fake_imdb.dart';
import '../support/fake_library.dart';
import '../support/fake_lists.dart';
import '../support/fake_sync.dart';
import '../support/tv.dart';

/// Lists on a television, with titles numbered [planned] on Planned and
/// [watching] on Watching.
Future<ProviderContainer> _pump(
  WidgetTester tester, {
  int planned = 0,
  List<ImdbTitle> watching = const [],
  bool resume = false,
  FakeImdbRepository? imdb,
  bool shell = false,
}) async {
  final now = DateTime.now();
  ListEntry entry(ImdbTitle t, WatchStatus status) =>
      ListEntry(title: t, status: status, updatedAt: now);
  final container = ProviderContainer(
    overrides: [
      collectionPlaces(const {}),
      initialSettingsProvider.overrideWithValue(const AppSettings()),
      ...watchListsOverrides([
        for (var n = 1; n <= planned; n++)
          entry(fakeTitle(n), WatchStatus.planned),
        for (final t in watching) entry(t, WatchStatus.watching),
      ]),
      ...followedSeriesOverrides([
        for (final t in watching)
          if (t.canHaveEpisodes == true)
            following(t, episode: 1, watchedAt: now),
      ]),
      ...syncOverrides(),
      ...libraryOverrides(),
      ...watchHistoryOverrides([
        if (resume)
          WatchEntry.of(
            PlaybackItem(title: fakeTitle(90)),
            position: const Duration(minutes: 30),
            duration: const Duration(hours: 2),
          ),
      ]),
      imdbRepositoryProvider.overrideWithValue(imdb ?? FakeImdbRepository()),
    ],
  );
  addTearDown(container.dispose);
  // The room the shell leaves a page.
  await pumpTv(
    tester,
    shell
        ? AppShell(
            pages: const {AppDestination.lists: ListsPage()},
            titlePage: (_) => const SizedBox(),
            personPage: (_) => const SizedBox(),
          )
        : const Padding(
            padding: EdgeInsets.fromLTRB(120, 8, 24, 8),
            child: ListsPage(),
          ),
    container: container,
    page: !shell,
  );
  return container;
}

final _planned = ListsSection.planned.label;

/// Goes down the rail to [section], opens it, and moves to its titles.
Future<void> _open(WidgetTester tester, String section) async {
  await _goTo(tester, Remote.down, section);
  await press(tester, Remote.select);
  expect(focusedLabel(), startsWith(section), reason: 'focus stays put');
  await press(tester, Remote.right);
}

/// Presses [direction] until what has focus is named [label] and so on.
Future<void> _goTo(
  WidgetTester tester,
  LogicalKeyboardKey direction,
  String label,
) async {
  bool there() => focusedLabel()?.startsWith(label) ?? false;
  for (var i = 0; i < 20 && !there(); i++) {
    await press(tester, direction);
  }
  expect(focusedLabel(), startsWith(label));
}

void main() {
  testWidgets('starts on the chosen list, empty or not', (tester) async {
    final container = await _pump(tester);
    expect(focusedLabel(), 'Watching');
    expectFocusVisible();
    await expectRemoteReachesAll(tester);
    for (final section in ListsSection.values) {
      container.read(listsSectionProvider.notifier).pick(section);
      await settleTv(tester);
      expect(focusedLabel(), isNotNull);
      await press(tester, Remote.left);
      expect(focusedLabel(), section.label);
      await press(tester, Remote.right);
      expect(focusedLabel(), 'Find something to watch');
    }
    await press(tester, Remote.select);
    expect(container.read(appDestinationProvider), AppDestination.search);
  });

  testWidgets('Left from the lists goes on to the navigation', (tester) async {
    final container = await _pump(tester, shell: true);
    container.read(appDestinationProvider.notifier).go(AppDestination.lists);
    await settleTv(tester);
    await _goTo(tester, Remote.down, _planned);
    await press(tester, Remote.left);
    expect(focusedLabel(), 'Lists');
    expect(container.read(appDestinationProvider), AppDestination.lists);
    await press(tester, Remote.right);
    expect(focusedLabel(), startsWith(_planned));
  });

  testWidgets('every list is walked and its titles reached', (tester) async {
    final container = await _pump(tester, planned: 5, resume: true);
    // Short, but narrowed, so the filters show.
    container.read(listFilterProvider.notifier).change(kind: ListKind.movies);
    await settleTv(tester);
    await expectRemoteReachesAll(tester);
    await _goTo(tester, Remote.left, 'Watching');
    await _open(tester, _planned);
    expect(focusedLabel(), startsWith('Title 1,'));
    expectFocusVisible();
    await expectRemoteReachesAll(tester);
  });

  testWidgets('moves between the rail and where the list was left', (
    tester,
  ) async {
    await _pump(tester, planned: 60);
    await _open(tester, _planned);
    await press(tester, Remote.down, times: 8, hold: true);
    expect(focusedLabel(), startsWith('Title 25,'), reason: 'three across');
    expectFocusVisible();
    await press(tester, Remote.right);
    await press(tester, Remote.left, times: 2);
    expect(focusedLabel(), startsWith(_planned));
    await press(tester, Remote.right);
    expect(focusedLabel(), startsWith('Title 25,'));
    // Passing over other lists does not lose the one chosen.
    await press(tester, Remote.left);
    await press(tester, Remote.down, times: 2);
    await press(tester, Remote.right);
    await press(tester, Remote.left);
    expect(focusedLabel(), startsWith(_planned));
  });

  testWidgets('a title that leaves the list hands focus to its neighbour', (
    tester,
  ) async {
    final container = await _pump(tester, planned: 5);
    await _open(tester, _planned);
    await press(tester, Remote.right);
    expect(focusedLabel(), startsWith('Title 2,'));
    final lists = container.read(watchListsProvider.notifier);
    await lists.set(fakeTitle(2), WatchStatus.completed);
    await settleTv(tester);
    expect(focusedLabel(), startsWith('Title 3,'));
    await press(tester, Remote.down);
    expect(focusedLabel(), startsWith('Title 5,'));
    await lists.set(fakeTitle(5), null);
    await settleTv(tester);
    expect(focusedLabel(), startsWith('Title 4,'));
    for (final n in [1, 3, 4]) {
      await lists.set(fakeTitle(n), null);
    }
    await settleTv(tester);
    expect(focusedLabel(), _planned, reason: 'nothing is left of it');
  });

  testWidgets('the last row is shown whole', (tester) async {
    await loadTvFonts();
    await _pump(tester, planned: 20);
    await _open(tester, _planned);
    await press(tester, Remote.down, times: 9);
    expect(focusedLabel(), startsWith('Title 19,'));
    expectFocusVisible();
    expect(
      tester.getRect(find.text('Title 19')).bottom,
      lessThan(540 * .95),
      reason: 'clear of overscan',
    );
  });

  testWidgets('a filter that hides everything is undone in place', (
    tester,
  ) async {
    final container = await _pump(tester, planned: 12);
    await _open(tester, _planned);
    await _goTo(tester, Remote.up, 'Find a title');
    await press(tester, Remote.select);
    await tester.enterText(find.byType(EditableText), 'nope');
    await settleTv(tester);
    await _goTo(tester, Remote.down, 'Show all');
    await press(tester, Remote.select);
    expect(container.read(listFilterProvider).narrows, isFalse);
    expect(focusedLabel(), startsWith('Title 1,'));

    await _goTo(tester, Remote.up, 'Find a title');
    await press(tester, Remote.select);
    await tester.enterText(find.byType(EditableText), 'title 11');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await settleTv(tester);
    expect(focusedLabel(), startsWith('Title 11,'));
    await _goTo(tester, Remote.up, 'Find a title');
    await press(tester, Remote.right);
    expect(focusedLabel(), 'Clear');
    await press(tester, Remote.select);
    expect(focusedLabel(), startsWith('Find a title'));
  });

  /// Three series on Watching, the first with an episode out.
  Future<void> pumpSeries(WidgetTester tester) {
    final shows = [
      for (final n in [2, 4, 6]) fakeTitle(n, series: true),
    ];
    ImdbEpisode episode(int n, int daysAgo) {
      final d = DateTime.now().subtract(Duration(days: daysAgo));
      return ImdbEpisode(
        title: ImdbTitle(id: 'tt91$n', title: 'Episode $n'),
        seasonNumber: 1,
        episodeNumber: n,
        releaseDate: ImdbDate(year: d.year, month: d.month, day: d.day),
      );
    }

    return _pump(
      tester,
      watching: shows,
      imdb: FakeImdbRepository(
        trending: shows,
        seasons: {
          for (final s in shows) s.id: [1],
        },
        episodes: {
          '${shows.first.id}/1': [episode(1, 9), episode(2, 2)],
          for (final s in shows.skip(1)) '${s.id}/1': [episode(1, 9)],
        },
      ),
    );
  }

  testWidgets('every new-episode switch is in reach', (tester) async {
    await pumpSeries(tester);
    await _open(tester, 'New episodes');
    expect(focusedLabel(), 'Show Title 2');
    await expectRemoteReachesAll(tester);
  });

  testWidgets('a series taken off the lists hands focus to the next', (
    tester,
  ) async {
    await pumpSeries(tester);
    await _open(tester, 'New episodes');
    await _goTo(tester, Remote.down, 'More info about Title 4');
    await press(tester, Remote.down);
    await _goTo(tester, Remote.right, 'Remove from lists');
    await press(tester, Remote.select);
    await _goTo(tester, Remote.right, 'Remove');
    await press(tester, Remote.select);
    expect(focusedLabel(), 'More info about Title 6');
    expectFocusVisible();
  });
}
