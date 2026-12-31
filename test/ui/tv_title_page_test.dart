import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/collections/models.dart';
import 'package:sentorr/collections/providers.dart';
import 'package:sentorr/imdb/models.dart';
import 'package:sentorr/lists/mark_watched.dart';
import 'package:sentorr/ui/components/hero_frame.dart';
import 'package:sentorr/ui/components/selection/selection_bar.dart';
import 'package:sentorr/ui/pages/person/person_page.dart';
import 'package:sentorr/ui/shared/title_route.dart';
import 'package:sentorr/watching/models.dart';

import '../support/tv.dart';
import 'tv_pages.dart';

TvImdb _series({int episodes = 3, int cast = 3}) => TvImdb(
  cast: cast,
  seasons: {
    'tt4': [1, 2],
  },
  episodes: {
    'tt4/1': [for (var n = 1; n <= episodes; n++) tvEpisode(1, n)],
    'tt4/2': [tvEpisode(2, 1), tvEpisode(2, 2)],
  },
);

final _movie = TitleRoute(tvTitle(1));
final _show = TitleRoute(tvTitle(4, series: true));

void main() {
  setUpAll(loadTvFonts);

  group('a movie', () {
    testWidgets('opens on Play, with what follows the hero in view', (
      tester,
    ) async {
      await openTv(tester, TvImdb(), _movie);
      expect(focusedLabel(), 'Play');
      expectFocusVisible();
      expect(find.byTooltip('Back'), findsNothing);
      expect(tester.getRect(find.byType(HeroFrame)).height, lessThan(330));
      expect(tester.getRect(find.text('Cast')).bottom, lessThan(tvSize.height));
      // The page has not moved from its top to show Play.
      expect(tester.getRect(find.text('Title 1').first).top, greaterThan(24));
      // Every action on one line.
      final play = tester.getRect(find.text('Play'));
      expect(
        tester.getRect(find.text('About')).center.dy,
        closeTo(play.center.dy, 1),
      );
      await press(tester, Remote.down);
      expect(focusedLabel(), contains('Ada'));
    });

    testWidgets('has everything in reach', (tester) async {
      await openTv(
        tester,
        TvImdb(),
        _movie,
        overrides: [
          movieCollectionProvider('tt1').overrideWith(
            (ref) async => MovieCollection(
              id: 1,
              name: 'The Collection',
              titles: [tvTitle(1), tvTitle(2)],
              released: {'tt1', 'tt2'},
            ),
          ),
        ],
      );
      await expectRemoteReachesAll(tester);
    });

    testWidgets('has people, genres and its synopsis behind About', (
      tester,
    ) async {
      await openTv(tester, TvImdb(), _movie);
      await pressUntil(tester, Remote.right, 'About');
      await press(tester, Remote.select);
      expect(find.text(plot), findsWidgets);
      await pressUntil(tester, Remote.down, 'Person 8');
      await pressUntil(tester, Remote.down, RegExp('Browse'));
      await pressUntil(tester, Remote.down, 'Close');
      await pressUntil(tester, Remote.up, 'Person 8');
      await press(tester, Remote.select);
      expect(find.byType(PersonPage), findsOneWidget);
    });

    testWidgets('keeps a long title whole', (tester) async {
      final long = ImdbTitle(
        id: 'tt1',
        title: 'The Remarkably Long Name of a Film That Takes Up Two Lines',
        plot: plot,
        rating: 7,
      );
      await openTv(tester, TvImdb()..hold = Completer(), TitleRoute(long));
      expect(tester.getRect(find.text(long.title)).top, greaterThan(24));
      expect(tester.getRect(find.text('Cast')).bottom, lessThan(tvSize.height));
    });

    testWidgets('is on Play while loading and after failing', (tester) async {
      final imdb = TvImdb()..hold = Completer();
      await openTv(tester, imdb, _movie);
      expect(focusedLabel(), 'Play');
      imdb.fail = true;
      imdb.hold!.complete();
      // Past the retries made without asking.
      for (var i = 0; i < 200; i++) {
        await tester.pump(const Duration(milliseconds: 500));
      }
      expect(focusedLabel(), 'Play');
      await press(tester, Remote.down);
      expect(focusedLabel(), 'Try again');
      imdb.fail = false;
      await press(tester, Remote.select);
      await settleTv(tester);
      expectFocusVisible();
      expect(find.text('Try again'), findsNothing);
    });

    testWidgets('shows spoilers from any review', (tester) async {
      await openTv(tester, TvImdb(), _movie);
      await pressUntil(tester, Remote.down, 'Gripping');
      await press(tester, Remote.down);
      expect(focusedLabel(), 'Show spoilers');
      await press(tester, Remote.select);
      expect(focusedLabel(), 'Show spoilers');
      await press(tester, Remote.up);
      await pressUntil(tester, Remote.right, 'That ending');
      await press(tester, Remote.select);
      expect(find.text('The twist is everything.'), findsWidgets);
      await goBack(tester);
      expect(focusedLabel(), contains('That ending'));
    });
  });

  group('a series', () {
    testWidgets('goes from Episodes to the next one to watch', (tester) async {
      final next = tvEpisode(2, 2);
      await openTv(
        tester,
        _series(),
        _show,
        history: [
          WatchEntry(
            title: next.title,
            series: _show.title,
            season: 2,
            episode: 2,
            position: const Duration(minutes: 10),
            duration: const Duration(minutes: 40),
            updatedAt: DateTime(2026, 5),
          ),
        ],
      );
      expect(focusedLabel(), contains('S2 E2'));
      await press(tester, Remote.right);
      expect(focusedLabel(), 'Episodes');
      await press(tester, Remote.select);
      expect(focusedLabel(), contains('Episode 2-2'));
      expectFocusVisible();
      // Down from the season also starts there, and it is the first row's
      // turn after.
      await press(tester, Remote.up);
      expect(focusedLabel(), contains('Episode 2-1'));
      await press(tester, Remote.up);
      expect(focusedLabel(), 'Season: Season 2');
    });

    testWidgets('picks a season, and acts on an episode to its right', (
      tester,
    ) async {
      final container = await openTv(tester, _series(), _show);
      await pressUntil(tester, Remote.down, 'Season: Season 1');
      await press(tester, Remote.select);
      await press(tester, Remote.down);
      await press(tester, Remote.select);
      expect(focusedLabel(), 'Season: Season 2');
      await press(tester, Remote.down);
      expect(focusedLabel(), contains('Episode 2-1'));
      await press(tester, Remote.right);
      expect(focusedLabel(), 'Mark watched');
      await press(tester, Remote.select);
      expect(focusedLabel(), 'Mark unwatched');
      expect(
        container.read(
          episodeSeenProvider(('tt4', (id: 'tt921', season: 2, episode: 1))),
        ),
        isTrue,
      );
      await press(tester, Remote.right);
      expect(focusedLabel(), 'Download');
      await press(tester, Remote.left, times: 2);
      expect(focusedLabel(), contains('Episode 2-1'));
    });

    testWidgets('has everything in reach', (tester) async {
      await openTv(tester, _series(episodes: 2, cast: 2), _show);
      await expectRemoteReachesAll(tester);
    });

    testWidgets('opens on the episode a link names', (tester) async {
      await openTv(
        tester,
        _series(),
        TitleRoute(_show.title, season: 2, episodeId: 'tt922'),
      );
      expect(focusedLabel(), contains('Episode 2-2'));
      expectFocusVisible();
    });

    testWidgets('opens on the part a link names', (tester) async {
      await openTv(
        tester,
        TvImdb(),
        TitleRoute(tvTitle(1), section: TitleSection.collection),
        overrides: [
          movieCollectionProvider('tt1').overrideWith(
            (ref) async => MovieCollection(
              id: 1,
              name: 'The Collection',
              titles: [tvTitle(2), tvTitle(1)],
              released: {'tt1', 'tt2'},
            ),
          ),
        ],
      );
      expect(focusedLabel(), 'Play Title 1');
      expectFocusVisible();
    });

    testWidgets('selects episodes and marks them', (tester) async {
      await openTv(tester, _series(), _show);
      await pressUntil(tester, Remote.down, 'Season: ');
      await press(tester, Remote.right);
      expect(focusedLabel(), 'Select');
      await press(tester, Remote.select);
      expect(focusedLabel(), 'Done');
      await press(tester, Remote.down);
      expect(focusedLabel(), startsWith('Select S1 E1'));
      await press(tester, Remote.select);
      await press(tester, Remote.down);
      await press(tester, Remote.select);
      expect(find.text('2 selected'), findsOneWidget);
      await press(tester, Remote.right);
      expect(focusedLabel(), 'Download');
      expectFocusVisible();
      await press(tester, Remote.left);
      expect(focusedLabel(), contains('Episode 1-2'));
      await press(tester, Remote.right);
      await pressUntil(tester, Remote.right, 'Stop selecting');
      await pressUntil(tester, Remote.left, 'Mark watched');
      await press(tester, Remote.select);
      expect(find.byType(SelectionBar), findsNothing);
      expect(focusedLabel(), contains('Episode 1-2'));
      expect(find.textContaining('Watched', findRichText: true), findsWidgets);
    });

    testWidgets('Back ends selecting before leaving', (tester) async {
      final container = await openTv(tester, _series(), _show);
      await pressUntil(tester, Remote.down, 'Season: ');
      await press(tester, Remote.right);
      await press(tester, Remote.select);
      await press(tester, Remote.down);
      await press(tester, Remote.select);
      await goBack(tester);
      expect(find.byType(SelectionBar), findsNothing);
      expect(focusedLabel(), contains('Episode 1-1'));
      expect(container.read(openRoutesProvider), hasLength(1));
      await goBack(tester);
      expect(container.read(openRoutesProvider), isEmpty);
      expect(focusedLabel(), 'Home row');
    });
  });

  group('come back to', () {
    testWidgets('is on the person opened, however far along', (tester) async {
      await openTv(tester, TvImdb(cast: 18), _movie);
      await press(tester, Remote.down);
      await press(tester, Remote.right, times: 14);
      final person = focusedLabel();
      expect(person, contains('Person 15'));
      await press(tester, Remote.select);
      expect(find.byType(PersonPage), findsOneWidget);
      expect(focusedLabel(), 'Filmography');
      await goBack(tester);
      expect(focusedLabel(), person);
      expectFocusVisible();
    });

    testWidgets('is on the title opened, in the season left', (tester) async {
      final container = await openTv(
        tester,
        _series(episodes: 8),
        _show,
        reduceMotion: false,
      );
      await pressUntil(tester, Remote.down, 'Season: ');
      await press(tester, Remote.select);
      await press(tester, Remote.down);
      await press(tester, Remote.select);
      await pressUntil(tester, Remote.down, 'Title 3');
      await press(tester, Remote.left);
      expect(focusedLabel(), contains('Title 2'));
      await press(tester, Remote.select);
      expect(container.read(openRoutesProvider), hasLength(2));
      expect(focusedLabel(), 'Play');
      await goBack(tester);
      expect(focusedLabel(), contains('Title 2'));
      expectFocusVisible();
      await pressUntil(tester, Remote.up, 'Season: Season 2');
    });

    testWidgets('leaves a viewer who moves on alone', (tester) async {
      final imdb = TvImdb();
      await openTv(tester, imdb, _movie);
      await press(tester, Remote.down);
      await press(tester, Remote.select);
      imdb.hold = Completer();
      await goBack(tester);
      expect(focusedLabel(), 'Play');
      await press(tester, Remote.right);
      final chosen = focusedLabel();
      imdb.hold!.complete();
      await settleTv(tester);
      expect(focusedLabel(), chosen);
    });
  });
}
