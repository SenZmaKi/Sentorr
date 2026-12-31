import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/app/services.dart';
import 'package:sentorr/downloads/manager.dart';
import 'package:sentorr/home/catalog_rows.dart';
import 'package:sentorr/home/watch_activity.dart';
import 'package:sentorr/imdb/models.dart';
import 'package:sentorr/library/models.dart';
import 'package:sentorr/lists/models.dart';
import 'package:sentorr/lists/notifier.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/settings/models.dart';
import 'package:sentorr/shared/net/online.dart';
import 'package:sentorr/ui/components/app_shell.dart';
import 'package:sentorr/ui/components/shelf.dart';
import 'package:sentorr/ui/pages/home/home_page.dart';
import 'package:sentorr/ui/pages/home/tv/billboard.dart';
import 'package:sentorr/ui/shared/title_route.dart';
import 'package:sentorr/watching/models.dart';

import '../support/fake_collections.dart';
import '../support/fake_following.dart';
import '../support/fake_history.dart';
import '../support/fake_imdb.dart';
import '../support/fake_library.dart';
import '../support/fake_lists.dart';
import '../support/fake_queue.dart';
import '../support/fake_sync.dart';
import '../support/fake_torrents.dart';
import '../support/tv.dart';

/// A trending chart that waits or fails when asked, and two search rows.
class _Imdb extends FakeImdbRepository {
  _Imdb() : super(trending: [for (var i = 1; i <= 4; i++) fakeTitle(i)]);

  Completer<void>? wait;
  bool failing = false;

  @override
  Future<List<ImdbTitle>> trendingTitles({
    int limit = 10,
    bool refresh = false,
    CancelToken? cancelToken,
  }) async {
    await wait?.future;
    if (failing) throw DioException(requestOptions: RequestOptions());
    return trending;
  }

  @override
  Future<ImdbPage<ImdbTitle>> searchTitles(
    ImdbSearchFilters filters, {
    int limit = 20,
    String? cursor,
    bool refresh = false,
    CancelToken? cancelToken,
  }) async => ImdbPage(
    // The first is named twice, as a search sometimes does.
    items: filters.typeIds.length == 2
        ? [fakeTitle(21), fakeTitle(22), fakeTitle(21)]
        : const [],
  );
}

class _Online extends OnlineNotifier {
  static bool probe = true;
  @override
  bool build() => probe;
  void turn(bool online) => state = online;
  @override
  Future<void> check() async => state = probe;
}

final _show = fakeTitle(50, series: true);
PlaybackItem _episode(int n) => PlaybackItem(
  title: fakeTitle(50 + n),
  series: _show,
  season: 1,
  episode: n,
);

WatchEntry _watching(PlaybackItem item, {int day = 1}) => WatchEntry.of(
  item,
  position: const Duration(minutes: 20),
  duration: const Duration(hours: 1),
  at: DateTime(2026, 1, day),
);

Future<ProviderContainer> _pump(
  WidgetTester tester, {
  _Imdb? imdb,
  bool online = true,
  List<PlaybackItem> watching = const [],
  bool downloaded = false,
  bool shell = false,
}) async {
  await loadTvFonts();
  final root = Directory.systemTemp.createTempSync('sentorr-tv-home-');
  addTearDown(() => root.deleteSync(recursive: true));
  _Online.probe = online;
  final container = ProviderContainer(
    retry: (_, _) => null,
    overrides: [
      initialSettingsProvider.overrideWithValue(const AppSettings()),
      ...syncOverrides(),
      ...watchListsOverrides(),
      ...followedSeriesOverrides(),
      ...watchHistoryOverrides([
        for (final (i, item) in watching.indexed) _watching(item, day: 28 - i),
      ]),
      collectionPlaces(const {}),
      ...libraryOverrides([
        if (downloaded)
          for (final item in [PlaybackItem(title: fakeTitle(1)), _episode(1)])
            LibraryEntry(
              item: item,
              downloadId: item.id,
              release: fakeRelease(1),
              fileIndex: 0,
              path: (File('${root.path}/${item.id}')..createSync()).path,
              addedAt: DateTime(2026),
            ),
      ]),
      downloadsProvider.overrideWith((ref) => Stream.value(const [])),
      downloadQueueProvider.overrideWithValue(FakeQueue(root)),
      imdbRepositoryProvider.overrideWithValue(imdb ?? _Imdb()),
      onlineProvider.overrideWith(_Online.new),
      // As the app has it, but without needing posters to load.
      featuredTitlesProvider.overrideWith(
        (ref) async =>
            (await ref.watch(catalogRowProvider(CatalogRow.trending).future))
                .take(3)
                .toList(),
      ),
    ],
  );
  addTearDown(container.dispose);
  await pumpTv(
    tester,
    shell
        ? AppShell(
            pages: const {AppDestination.home: HomePage()},
            titlePage: (_) => const SizedBox(),
            personPage: (_) => const SizedBox(),
          )
        : const HomePage(),
    container: container,
    page: !shell,
  );
  addTearDown(() => tester.pumpWidget(const SizedBox()));
  return container;
}

Finder _said(String text) =>
    find.descendant(of: find.byType(BillboardCopy), matching: find.text(text));

Rect _row(WidgetTester tester, String title) =>
    tester.getRect(find.widgetWithText(Shelf, title));

/// The focused row is whole, its text included, beneath the billboard.
void _expectRowShown(WidgetTester tester, String title) {
  final row = _row(tester, title);
  expect(
    row.top,
    greaterThanOrEqualTo(tester.getRect(find.byType(BillboardCopy)).bottom - 1),
  );
  expect(row.bottom, lessThanOrEqualTo(tvSize.height + 1));
}

void main() {
  testWidgets('starts on Play, with the first row in view', (tester) async {
    await _pump(tester);
    expect(focusedLabel(), 'Play');
    expect(_said('Title 1'), findsOneWidget);
    // Well over half of a poster.
    expect(tvSize.height - _row(tester, 'Trending now').top, greaterThan(180));
    expect(tester.takeException(), isNull);
  });

  testWidgets('in the app, whole rows fit and Left reaches the rail', (
    tester,
  ) async {
    await _pump(tester, shell: true, watching: [_episode(1)]);
    expect(focusedLabel(), 'Play');
    await press(tester, Remote.left);
    expect(focusedLabel(), 'Home');
    await press(tester, Remote.right);
    expect(focusedLabel(), 'Play');
    for (final row in ['Continue watching', 'Trending now', 'Popular series']) {
      await press(tester, Remote.down);
      _expectRowShown(tester, row);
      expect(find.text('Play').hitTestable(), findsNothing);
    }
    // The next row's heading peeks beneath.
    await press(tester, Remote.up);
    expect(_row(tester, 'Popular series').top, lessThan(tvSize.height - 24));
    await press(tester, Remote.left, times: 3);
    expect(focusedLabel(), 'Home');
  });

  testWidgets('Next steps through the featured titles, and stays put', (
    tester,
  ) async {
    final c = await _pump(tester);
    await tester.pump(const Duration(seconds: 30));
    expect(_said('Title 1'), findsOneWidget);
    await press(tester, Remote.right, times: 2);
    expect(focusedLabel(), 'Next title');
    await press(tester, Remote.select);
    expect(_said('Title 2'), findsOneWidget);
    // New rows meanwhile leave it alone.
    c.invalidate(catalogRowProvider(CatalogRow.trending));
    await settleTv(tester);
    expect(_said('Title 2'), findsOneWidget);
    expect(focusedLabel(), 'Next title');
    await press(tester, Remote.select, times: 2);
    expect(_said('Title 1'), findsOneWidget);
    await press(tester, Remote.left);
    expect(focusedLabel(), 'Details');
    await press(tester, Remote.select);
    expect(
      (c.read(openRoutesProvider).single as TitleRoute).title.id,
      fakeTitle(1).id,
    );
  });

  testWidgets('describes the focused tile, then the featured title again', (
    tester,
  ) async {
    await _pump(tester);
    await press(tester, Remote.down);
    await press(tester, Remote.right);
    expect(focusedLabel(), startsWith('Number 2 trending'));
    expect(_said('Title 2'), findsOneWidget);
    expect(_said('Plot 2'), findsOneWidget);
    _expectRowShown(tester, 'Trending now');
    await press(tester, Remote.down);
    expect(_said('Title 21'), findsOneWidget);
    _expectRowShown(tester, 'Popular series');
    await press(tester, Remote.up, times: 2);
    expect(focusedLabel(), 'Play');
    expect(_said('Title 1'), findsOneWidget);
  });

  testWidgets('a title named twice in a row is two tiles', (tester) async {
    await _pump(tester);
    await press(tester, Remote.down, times: 2);
    await press(tester, Remote.right, times: 2);
    expect(focusedLabel(), startsWith('Title 21'));
    expectFocusVisible();
    await press(tester, Remote.right);
    expect(focusedLabel(), 'See all');
    expect(tester.takeException(), isNull);
  });

  testWidgets('all of it is in reach', (tester) async {
    await _pump(
      tester,
      watching: [
        _episode(1),
        PlaybackItem(title: fakeTitle(60)),
      ],
    );
    await expectRemoteReachesAll(tester);
  });

  testWidgets('a row arriving above the focused one does not move it', (
    tester,
  ) async {
    final c = await _pump(tester);
    final lists = c.read(watchListsProvider.notifier);
    await press(tester, Remote.down);
    await press(tester, Remote.right);
    final label = focusedLabel();
    final before = _row(tester, 'Trending now').top;
    await lists.set(fakeTitle(70), WatchStatus.planned);
    await tester.pump();
    expect(_row(tester, 'Trending now').top, closeTo(before, 0.01));
    await settleTv(tester);
    expect(_row(tester, 'Trending now').top, closeTo(before, 0.01));
    expect(focusedLabel(), label);
    await press(tester, Remote.up);
    expect(focusedLabel(), startsWith('Title 70'));
  });

  testWidgets('nor one arriving while the page is on its way', (tester) async {
    final c = await _pump(tester);
    await tester.sendKeyEvent(Remote.down);
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 50));
    await c
        .read(watchListsProvider.notifier)
        .set(fakeTitle(70), WatchStatus.planned);
    await settleTv(tester);
    expect(focusedLabel(), startsWith('Number 1 trending'));
    _expectRowShown(tester, 'Trending now');
  });

  testWidgets('waits on the billboard for titles to feature', (tester) async {
    final imdb = _Imdb()..wait = Completer();
    await _pump(tester, imdb: imdb);
    expect(focusedLabel(), 'Loading featured titles');
    imdb.wait!.complete();
    await settleTv(tester);
    expect(focusedLabel(), 'Play');
  });

  testWidgets('a failure is retried from the billboard', (tester) async {
    final imdb = _Imdb()..failing = true;
    await _pump(tester, imdb: imdb);
    expect(focusedLabel(), 'Try again');
    await press(tester, Remote.select);
    expect(focusedLabel(), 'Try again');
    imdb.failing = false;
    await press(tester, Remote.select);
    expect(focusedLabel(), 'Play');
  });

  testWidgets('and from its row, where focus stays', (tester) async {
    final imdb = _Imdb()..failing = true;
    await _pump(tester, imdb: imdb);
    await press(tester, Remote.down);
    expect(focusedLabel(), 'Try again');
    _expectRowShown(tester, 'Trending now');
    imdb.failing = false;
    await press(tester, Remote.select);
    expect(focusedLabel(), startsWith('Number 1 trending'));
  });

  testWidgets('Continue is one press a row, its links in the preview', (
    tester,
  ) async {
    final c = await _pump(
      tester,
      watching: [
        _episode(1),
        PlaybackItem(title: fakeTitle(60)),
      ],
    );
    await press(tester, Remote.down);
    expect(focusedLabel(), startsWith('Resume Title 50'));
    expect(_said('Title 50'), findsOneWidget);
    await press(tester, Remote.down);
    expect(focusedLabel(), startsWith('Number '));
    await press(tester, Remote.up);

    await press(tester, Remote.select, times: 2, hold: true);
    expect(focusedLabel(), 'Resume');
    await expectRemoteReachesAll(tester);
    await press(tester, Remote.up, times: 3);
    await press(tester, Remote.down);
    expect(focusedLabel(), isNotNull);
    await tester.binding.handlePopRoute();
    await settleTv(tester);
    expect(focusedLabel(), startsWith('Resume Title 50'));
    expect(c.read(openRoutesProvider), isEmpty);
  });

  testWidgets('removing from Continue goes on to its neighbour', (
    tester,
  ) async {
    final c = await _pump(
      tester,
      watching: [
        _episode(1),
        PlaybackItem(title: fakeTitle(60)),
      ],
    );
    Future<void> remove() async {
      await press(tester, Remote.select, times: 2, hold: true);
      for (var i = 0; i < 6 && focusedLabel() != 'Remove'; i++) {
        await press(tester, i == 3 ? Remote.down : Remote.right);
      }
      expect(focusedLabel(), 'Remove');
      await press(tester, Remote.select);
      for (var i = 0; i < 4 && focusedLabel() != 'Remove'; i++) {
        await press(tester, Remote.right);
      }
      expect(focusedLabel(), 'Remove');
      await press(tester, Remote.select);
      await settleTv(tester);
    }

    await press(tester, Remote.down);
    await remove();
    expect(c.read(takenOffShelfProvider), {_show.id});
    expect(focusedLabel(), startsWith('Resume Title 60'));
    await remove();
    expect(focusedLabel(), 'Play');
    expectFocusVisible();
  });

  testWidgets('offline it plays downloads, and focus survives the switch', (
    tester,
  ) async {
    final c = await _pump(
      tester,
      downloaded: true,
      watching: [
        _episode(1),
        PlaybackItem(title: fakeTitle(60)),
      ],
    );
    await press(tester, Remote.down);
    final online = c.read(onlineProvider.notifier) as _Online;
    online.turn(false);
    await settleTv(tester);
    expect(focusedLabel(), startsWith('Resume Title 50'));
    await press(tester, Remote.down);
    expect(focusedLabel(), startsWith('Play '));
    _expectRowShown(tester, 'Downloaded');
    await expectRemoteReachesAll(tester);
    // That row goes when back online, to the one before it.
    await press(tester, Remote.up, times: 4);
    await press(tester, Remote.down, times: 2);
    expect(focusedLabel(), startsWith('Play '));
    online.turn(true);
    await settleTv(tester);
    expect(focusedLabel(), startsWith('Resume Title 50'));
    expectFocusVisible();
  });

  testWidgets('offline with nothing to play, it can check again', (
    tester,
  ) async {
    await _pump(tester, online: false);
    expect(_said('You’re offline'), findsOneWidget);
    expect(focusedLabel(), 'Check connection');
    await press(tester, Remote.select);
    expect(focusedLabel(), 'Check connection');
    _Online.probe = true;
    await press(tester, Remote.select);
    expect(focusedLabel(), 'Play');
  });
}
