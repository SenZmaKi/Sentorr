import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/app/services.dart';
import 'package:sentorr/backup/watch_backup.dart';
import 'package:sentorr/following/notifier.dart';
import 'package:sentorr/home/watch_activity.dart';
import 'package:sentorr/lists/models.dart';
import 'package:sentorr/lists/notifier.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/titles/pick_up.dart';
import 'package:sentorr/ui/pages/home/continue_shelf.dart';
import 'package:sentorr/ui/pages/home/home_layout.dart';
import 'package:sentorr/ui/shared/layout/layout_size.dart';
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

const _hour = Duration(hours: 1);

void main() {
  final movie = fakeTitle(1), show = fakeTitle(2, series: true);
  PlaybackItem episode(int n) => PlaybackItem(
    title: fakeTitle(20 + n),
    series: show,
    season: 1,
    episode: n,
  );

  /// A movie left partway and a series whose next episode is suggested.
  Future<ProviderContainer> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(
      overrides: [
        ...watchListsOverrides([
          for (final t in [movie, show])
            ListEntry(
              title: t,
              status: WatchStatus.watching,
              updatedAt: DateTime(2026),
            ),
        ]),
        ...watchHistoryOverrides([
          WatchEntry.of(
            PlaybackItem(title: movie),
            position: _hour * .5,
            duration: _hour,
          ),
          WatchEntry.of(episode(3), position: _hour, duration: _hour),
        ]),
        ...followedSeriesOverrides([following(show, episode: 3)]),
        ...libraryOverrides(),
        ...syncOverrides(),
        collectionPlaces(const {}),
        imdbRepositoryProvider.overrideWithValue(FakeImdbRepository()),
        pickUpProvider(show.id)
            .overrideWith((ref) => PickUp(season: 1, item: episode(4))),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: buildSentorrTheme(Brightness.dark),
          home: Scaffold(
            body: SingleChildScrollView(
              child: HomeLayout(
                layout: LayoutSize(const Size(1440, 1000)),
                textScaler: TextScaler.noScaling,
                child: const ContinueWatchingShelf(editable: true),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return container;
  }

  Future<void> choose(WidgetTester tester, String label) async {
    await tester.pumpAndSettle();
    await tester.tap(find.text(label).last);
    await tester.pumpAndSettle();
  }

  Set<String> takenOff(ProviderContainer c) => c.read(takenOffShelfProvider);

  testWidgets('a suggested next episode can be removed, keeping progress', (
    tester,
  ) async {
    final c = await pump(tester);
    expect(find.text('Title 24'), findsOneWidget);
    final remove = find.byTooltip('Remove from Continue watching');
    expect(remove, findsNWidgets(2));
    // The suggestion is the older of the two.
    await tester.tap(remove.last, warnIfMissed: false);
    await choose(tester, 'Remove');
    expect(takenOff(c), hasLength(1));
    expect(c.read(followedProvider(show.id))!.reached.episode, 3);
    expect(c.read(watchHistoryProvider), hasLength(2));
    expect(c.read(watchStatusProvider(show.id)), WatchStatus.watching);
  });

  testWidgets('clearing hides everything until it is played again', (
    tester,
  ) async {
    final c = await pump(tester);
    await tester.tap(find.text('Clear all'));
    await choose(tester, 'Clear');
    expect(takenOff(c), {movie.id, show.id});
    expect(find.byType(HomeLayout), findsOneWidget);
    expect(find.text('Clear all'), findsNothing);
    // Nothing was lost.
    expect(c.read(watchHistoryProvider), hasLength(2));
    expect(c.read(followedProvider(show.id))!.reached.episode, 3);

    // It survives a backup, and playing brings only that title back.
    final snapshot = c.read(watchHistoryProvider.notifier).snapshot;
    final back = WatchBackup.decode(WatchBackup.encode(snapshot));
    expect(back.hidden.keys.toSet(), {movie.id, show.id});
    await c
        .read(watchHistoryProvider.notifier)
        .record(
          PlaybackItem(title: movie),
          position: _hour * .6,
          duration: _hour,
        );
    expect(takenOff(c), {show.id});
  });

  testWidgets('forgetting progress is a separate choice', (tester) async {
    final c = await pump(tester);
    await tester.tap(find.text('Clear all'));
    await choose(tester, 'Forget progress');
    expect(c.read(watchHistoryProvider), isEmpty);
    final s = c.read(followedProvider(show.id))!;
    expect(s.manual, isTrue);
    expect(s.watched('x', season: 1, episode: 1), isFalse);
    expect(s.newAfter, (season: 1, episode: 3));
    expect(c.read(continueWatchingProvider).value, isEmpty);
  });

  testWidgets('cancelling changes nothing', (tester) async {
    final c = await pump(tester);
    await tester.tap(find.text('Clear all'));
    await choose(tester, 'Cancel');
    expect(takenOff(c), isEmpty);
    expect(find.text('Clear all'), findsOneWidget);
  });
}
