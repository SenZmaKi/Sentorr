import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/ui/components/hero_frame.dart';
import 'package:sentorr/ui/pages/person/filmography_row.dart';
import 'package:sentorr/ui/shared/title_route.dart';

import '../support/tv.dart';
import 'tv_pages.dart';

const _route = PersonRoute(ada);

void main() {
  setUpAll(loadTvFonts);

  testWidgets('opens on Filmography, which leads to the roles', (tester) async {
    await openTv(tester, TvImdb(), _route);
    expect(focusedLabel(), 'Filmography');
    expect(find.byTooltip('Back'), findsNothing);
    expect(tester.getRect(find.byType(HeroFrame)).height, lessThan(330));
    expect(
      tester.getRect(find.text('Known for')).bottom,
      lessThan(tvSize.height),
    );
    await press(tester, Remote.select);
    expect(focusedLabel(), startsWith('Acting'));
    expectFocusVisible();
  });

  testWidgets('has everything in reach', (tester) async {
    await openTv(tester, TvImdb(), _route);
    await expectRemoteReachesAll(tester);
  });

  testWidgets('has something to press while loading and after failing', (
    tester,
  ) async {
    final imdb = TvImdb()..hold = Completer();
    await openTv(tester, imdb, _route);
    expect(focusedLabel(), 'Open on IMDb');
    imdb.fail = true;
    imdb.hold!.complete();
    for (var i = 0; i < 200; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }
    expect(focusedLabel(), 'Try again');
    imdb.fail = false;
    await press(tester, Remote.select);
    await settleTv(tester);
    expect(focusedLabel(), 'Filmography');
  });

  testWidgets('the biography can be read to its end', (tester) async {
    await openTv(tester, TvImdb(), _route);
    await press(tester, Remote.right);
    expect(focusedLabel(), 'Biography');
    await press(tester, Remote.select);
    await pressUntil(tester, Remote.down, 'Close', most: 60);
    expect(
      tester.getRect(find.text('Paragraph 39 of her life.')).bottom,
      lessThan(tester.getRect(find.text('Close')).top),
    );
    await goBack(tester);
    expect(focusedLabel(), 'Biography');
  });

  testWidgets('the career strip goes credit by credit', (tester) async {
    final container = await openTv(tester, TvImdb(), _route);
    await press(tester, Remote.select);
    await press(tester, Remote.down);
    expect(focusedLabel(), startsWith('2 credits from'));
    // The latest is picked.
    expect(find.textContaining('2004', findRichText: true), findsWidgets);
    await press(tester, Remote.left);
    await press(tester, Remote.select);
    expect(
      (container.read(openRoutesProvider).last as TitleRoute).title.id,
      'tt1',
    );
    await goBack(tester);
    expect(focusedLabel(), startsWith('2 credits from'));
  });

  testWidgets('a credit has its episodes to its right', (tester) async {
    final container = await openTv(tester, TvImdb(), _route);
    await press(tester, Remote.select);
    await pressUntil(tester, Remote.down, 'Title 4');
    await press(tester, Remote.right);
    expect(focusedLabel(), 'Show their 2 episodes of Title 4');
    await press(tester, Remote.select);
    expect(focusedLabel(), contains('Episode 1-1'));
    await press(tester, Remote.down);
    await press(tester, Remote.select);
    expect(
      (container.read(openRoutesProvider).last as TitleRoute).episodeId,
      'tt912',
    );
    await goBack(tester);
    expect(focusedLabel(), 'Show their 2 episodes of Title 4');
  });

  testWidgets('a long filmography grows on from its end and folds back', (
    tester,
  ) async {
    final imdb = TvImdb(
      person: tvPerson(credits: [for (var i = 1; i <= 30; i++) film(i)]),
    );
    final container = await openTv(tester, imdb, _route);
    expect(find.byType(FilmographyRow), findsNWidgets(10));
    await press(tester, Remote.select);
    await pressUntil(tester, Remote.down, 'Show more');
    await press(tester, Remote.select);
    expect(find.byType(FilmographyRow), findsNWidgets(30));
    final eleventh = tester
        .widget<FilmographyRow>(find.byType(FilmographyRow).at(10))
        .credit
        .title;
    expect(focusedLabel(), contains(eleventh.title));

    // Back to it from what it opened.
    await press(tester, Remote.select);
    expect(container.read(openRoutesProvider), hasLength(2));
    await goBack(tester);
    expect(find.byType(FilmographyRow), findsNWidgets(30));
    expect(focusedLabel(), contains(eleventh.title));
    expectFocusVisible();

    await pressUntil(tester, Remote.down, RegExp('Show fewer|Back to roles'));
    await pressUntil(tester, Remote.right, 'Back to roles');
    await press(tester, Remote.select);
    expect(focusedLabel(), 'Top rated first');
    expectFocusVisible();
  });

  group('photos', () {
    testWidgets('all open, a press apart, and Back returns to the one '
        'opened', (tester) async {
      final imdb = TvImdb(
        person: tvPerson(photos: 3, photosCursor: 'more'),
        morePhotos: [photo(4), photo(5)],
      );
      await openTv(tester, imdb, _route);
      await pressUntil(tester, Remote.down, 'Open photo 1');
      await press(tester, Remote.right);
      expect(focusedLabel(), 'Open photo 2');
      await press(tester, Remote.select);
      expect(focusedLabel(), 'Photo 2');
      expectFocusVisible();
      for (final n in [3, 4, 5, 5]) {
        await press(tester, Remote.right);
        expect(focusedLabel(), 'Photo $n');
      }
      await press(tester, Remote.down);
      expect(focusedLabel(), 'Photo 5');
      await press(tester, Remote.left);
      expect(focusedLabel(), 'Photo 4');
      await goBack(tester);
      expect(focusedLabel(), 'Open photo 2');
      expectFocusVisible();
      await press(tester, Remote.right, times: 3);
      expect(focusedLabel(), 'Open photo 5');
    });
  });
}
