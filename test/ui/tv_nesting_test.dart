import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/ui/components/buttons.dart';
import 'package:sentorr/ui/components/cards/card_parts.dart';
import 'package:sentorr/ui/components/cards/poster_card.dart';
import 'package:sentorr/ui/components/cards/preview_card.dart';
import 'package:sentorr/ui/components/cards/resume_card.dart';
import 'package:sentorr/ui/components/focus_frame.dart';
import 'package:sentorr/ui/components/hover_preview.dart';
import 'package:sentorr/ui/components/inline_link.dart';
import 'package:sentorr/ui/components/interactive.dart';
import 'package:sentorr/ui/components/remote/remote.dart';
import 'package:sentorr/ui/components/shelf.dart';
import 'package:sentorr/ui/pages/home/featured_hero.dart';

import '../support/tv.dart';

SButton _button(String label) => SButton(label: label, onPressed: () {});

Shelf _shelf(
  String name,
  IndexedWidgetBuilder tile, {
  int count = 4,
  double height = 460,
}) => Shelf(
  icon: Icons.movie_outlined,
  title: name,
  tileWidth: 240,
  tileHeight: height,
  artworkHeight: 135,
  gutter: 24,
  itemCount: count,
  itemBuilder: tile,
);

Widget _poster(String label) => PosterCard(
  title: label,
  meta: const [],
  artwork: const SizedBox(),
  semanticLabel: label,
  onTap: () {},
  onPlay: () {},
);

Widget _page(List<Widget> children) =>
    SingleChildScrollView(child: Column(children: children));

void main() {
  testWidgets('a hero opens to its actions with Down', (tester) async {
    await pumpTv(
      tester,
      _page([
        FeaturedHero(
          title: 'Film',
          facts: const [],
          synopsis: '',
          artwork: const SizedBox(),
          onPlay: () {},
          onDetails: () {},
          pager: Row(
            mainAxisSize: MainAxisSize.min,
            children: [_button('1'), _button('2')],
          ),
        ),
        _shelf('Trending', (_, i) => _poster('t$i')),
      ]),
    );
    await press(tester, Remote.down);
    expect(focusedLabel(), 'Details for Film');
    await press(tester, Remote.down);
    expect(focusedLabel(), 'Play');
    // One ring at a time.
    expect(
      tester
          .widgetList<FocusFrame>(find.byType(FocusFrame))
          .where((f) => f.focused),
      hasLength(1),
    );
    await press(tester, Remote.right);
    expect(focusedLabel(), '1');
    await press(tester, Remote.left);
    expect(focusedLabel(), 'Play');
    await press(tester, Remote.down);
    expect(focusedLabel(), startsWith('t'));
    await press(tester, Remote.up);
    expect(focusedLabel(), 'Play');
    await press(tester, Remote.up);
    expect(focusedLabel(), 'Details for Film');
    await expectRemoteReachesAll(tester);
  });

  testWidgets('posters never stop on their hover Play', (tester) async {
    await pumpTv(
      tester,
      _page([
        InitialFocus(child: _shelf('a', (_, i) => _poster('a$i'))),
        _shelf('b', (_, i) => _poster('b$i')),
      ]),
    );
    await press(tester, Remote.down);
    expect(focusedLabel(), 'b0');
    await press(tester, Remote.right);
    expect(focusedLabel(), 'b1');
    await press(tester, Remote.up);
    expect(focusedLabel(), 'a0');
  });

  testWidgets("a tile's links are below it, and skipped climbing back", (
    tester,
  ) async {
    Widget card(int i) => ResumeCard(
      title: 'c$i',
      meta: const [],
      artwork: const SizedBox(),
      progress: 0.5,
      onTap: () {},
      onRemove: () {},
      titleLink: InlineLink(
        onTap: () {},
        semanticLabel: 'About $i',
        child: Text('c$i'),
      ),
    );
    await pumpTv(
      tester,
      _page([
        InitialFocus(
          child: _shelf('a', (_, i) => card(i), count: 2, height: 240),
        ),
        _shelf('b', (_, i) => _poster('b$i')),
      ]),
    );
    expect(focusedLabel(), 'Resume c0');
    await press(tester, Remote.down);
    expect(focusedLabel(), 'About 0');
    await press(tester, Remote.right);
    expect(focusedLabel(), 'Resume c1');
    await press(tester, Remote.down, times: 2);
    expect(focusedLabel(), startsWith('b'));
    await press(tester, Remote.up);
    expect(focusedLabel(), 'Resume c1');
    await expectRemoteReachesAll(tester);
  });

  testWidgets("a list line's actions are to its right", (tester) async {
    Widget line(String name) => Interactive(
      onTap: () {},
      semanticLabel: name,
      builder: (_, _) => SizedBox(
        height: 80,
        child: Row(
          children: [
            Expanded(child: Text(name)),
            _button('Pause $name'),
            _button('Delete $name'),
          ],
        ),
      ),
    );
    await pumpTv(
      tester,
      Padding(
        padding: const EdgeInsets.all(48),
        child: Column(children: [line('one'), line('two')]),
      ),
    );
    await press(tester, Remote.down);
    expect(focusedLabel(), 'one');
    await press(tester, Remote.right, times: 2);
    expect(focusedLabel(), 'Delete one');
    await press(tester, Remote.left, times: 2);
    expect(focusedLabel(), 'one');
    await press(tester, Remote.down);
    expect(focusedLabel(), 'two');
    await expectRemoteReachesAll(tester);
  });

  group('a held preview', () {
    Future<List<String>> open(WidgetTester tester, {bool plays = true}) async {
      await loadTvFonts();
      final done = <String>[];
      await pumpTv(
        tester,
        Center(
          child: InitialFocus(
            child: HoverPreview(
              preview: (_) => PreviewCard(
                title: 'Film',
                artwork: const SizedBox(),
                facts: const [MetaItem('2020')],
                eyebrow: 'Series',
                onEyebrow: () => done.add('series'),
                onPrimary: plays ? () => done.add('play') : null,
                onOpen: () => done.add('details'),
                extraActions: [_button('List'), _button('Download')],
              ),
              child: _button('Tile'),
            ),
          ),
        ),
      );
      await press(tester, Remote.select, times: 2, hold: true);
      expect(find.byType(PreviewCard), findsOneWidget);
      return done;
    }

    testWidgets('starts on Play, with the card around it', (tester) async {
      final done = await open(tester);
      expect(focusedLabel(), 'Play');
      await press(tester, Remote.right);
      expect(focusedLabel(), 'List');
      await press(tester, Remote.up, times: 2);
      await press(tester, Remote.select);
      expect(done, ['details']);
    });

    testWidgets('has all of it in reach', (tester) async {
      await open(tester);
      await expectRemoteReachesAll(tester);
    });

    testWidgets('or the first action there is', (tester) async {
      await open(tester, plays: false);
      expect(focusedLabel(), 'List');
    });
  });
}
