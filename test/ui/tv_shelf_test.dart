import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/ui/components/interactive.dart';
import 'package:sentorr/ui/components/remote/remote.dart';
import 'package:sentorr/ui/components/section_header.dart';
import 'package:sentorr/ui/components/shelf.dart';
import 'package:sentorr/ui/shared/layout/adaptive.dart';
import 'package:sentorr/ui/shared/theme/theme.dart';

import '../support/tv.dart';

Widget _button(String label, {VoidCallback? onTap}) => Interactive(
  onTap: onTap ?? () {},
  semanticLabel: label,
  builder: (_, _) => SizedBox(width: 120, height: 48, child: Text(label)),
);

Widget _shelf(
  String name, {
  int count = 20,
  List<String>? items,
  Widget? action,
  Widget? link,
  Widget? message,
}) => Shelf(
  icon: Icons.movie_outlined,
  title: name,
  tileWidth: 160,
  tileHeight: 240,
  artworkHeight: 240,
  gutter: 24,
  itemCount: items?.length ?? count,
  itemId: items == null ? null : (i) => items[i],
  action: action,
  subtitleLink: link,
  message: message,
  itemBuilder: (_, i) => Interactive(
    onTap: () {},
    semanticLabel: items?[i] ?? '$name $i',
    borderRadius: Radii.card,
    builder: (_, _) => Text(items?[i] ?? '$name $i'),
  ),
);

Widget _page(List<Widget> children) =>
    SingleChildScrollView(child: Column(children: children));

void main() {
  testWidgets('Right walks to the end of a shelf and stops', (tester) async {
    await pumpTv(
      tester,
      _page([InitialFocus(child: _shelf('a')), _shelf('b')]),
    );
    expect(focusedLabel(), 'a 0');
    for (var i = 1; i < 20; i++) {
      await press(tester, Remote.right);
      expect(focusedLabel(), 'a $i');
      expectFocusVisible();
    }
    await press(tester, Remote.right, times: 2);
    expect(focusedLabel(), 'a 19');
  });

  testWidgets('a held key keeps to its row, missing no tile', (tester) async {
    await pumpTv(
      tester,
      _page([InitialFocus(child: _shelf('a', count: 60)), _shelf('b')]),
    );
    await press(tester, Remote.right, times: 30, hold: true);
    expect(focusedLabel(), 'a 30');
    expectFocusVisible();
    await press(tester, Remote.right, times: 60, hold: true);
    expect(focusedLabel(), 'a 59');
    await press(tester, Remote.left, times: 59, hold: true);
    expect(focusedLabel(), 'a 0');
    expectFocusVisible();
  });

  testWidgets('Up and Down return to each row where it was left', (
    tester,
  ) async {
    await pumpTv(
      tester,
      _page([InitialFocus(child: _shelf('a')), _shelf('b'), _shelf('c')]),
    );
    await press(tester, Remote.right, times: 9);
    await press(tester, Remote.down);
    expect(focusedLabel(), startsWith('b '));
    await press(tester, Remote.right, times: 3);
    final inB = focusedLabel();
    await press(tester, Remote.up);
    expect(focusedLabel(), 'a 9');
    await press(tester, Remote.down);
    expect(focusedLabel(), inB);
    expectFocusVisible();
  });

  testWidgets('moving along a row never moves the page', (tester) async {
    await pumpTv(
      tester,
      _page([_shelf('a'), InitialFocus(child: _shelf('b')), _shelf('c')]),
    );
    final page = tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position;
    final at = page.pixels;
    expect(at, greaterThan(0));
    await press(tester, Remote.right, times: 8);
    expect(page.pixels, at);
    // Its header shows above it, and the next row beneath.
    expect(tester.getRect(find.text('b')).top, greaterThan(0));
    expect(tester.getRect(find.text('c')).top, lessThan(tvSize.height));
  });

  testWidgets('a header action ends its row, and is passed over', (
    tester,
  ) async {
    await pumpTv(
      tester,
      _page([
        InitialFocus(child: _shelf('a', count: 5)),
        _shelf('b', count: 2, action: _button('See all')),
        _shelf('c', count: 5),
      ]),
    );
    expect(find.text('See all'), findsOneWidget);
    await press(tester, Remote.right, times: 2);
    // Right above it, and still a tile is what Down goes to.
    await press(tester, Remote.down);
    expect(focusedLabel(), startsWith('b '));
    await press(tester, Remote.down);
    expect(focusedLabel(), startsWith('c '));
    await press(tester, Remote.up, times: 2);
    expect(focusedLabel(), 'a 2');
    await press(tester, Remote.down);
    await press(tester, Remote.right, times: 3);
    expect(focusedLabel(), 'See all');
    expectFocusVisible();
    await press(tester, Remote.left);
    expect(focusedLabel(), 'b 1');
    await expectRemoteReachesAll(tester);
  });

  testWidgets('a header link ends its row too', (tester) async {
    await pumpTv(
      tester,
      _page([
        _button('top'),
        InitialFocus(child: _shelf('a', count: 2, link: _button('Because'))),
      ]),
    );
    await press(tester, Remote.up);
    expect(focusedLabel(), 'top');
    await expectRemoteReachesAll(tester);
  });

  testWidgets('with no tiles the header keeps its action', (tester) async {
    await pumpTv(
      tester,
      _page([
        InitialFocus(child: _shelf('a', count: 5)),
        _shelf('b', message: _button('Retry'), action: _button('See all')),
        _shelf('c', count: 5),
      ]),
    );
    await expectRemoteReachesAll(tester);
  });

  testWidgets('the action waits for tiles still loading', (tester) async {
    late StateSetter set;
    var loaded = false;
    await pumpTv(
      tester,
      StatefulBuilder(
        builder: (_, setState) {
          set = setState;
          return _page([
            InitialFocus(
              child: Shelf(
                icon: Icons.movie_outlined,
                title: 'a',
                tileWidth: 160,
                tileHeight: 240,
                artworkHeight: 240,
                gutter: 24,
                itemCount: loaded ? 4 : 3,
                action: _button('See all'),
                itemBuilder: (_, i) =>
                    i < 2 || loaded ? _button('$i') : const SizedBox(),
              ),
            ),
          ]);
        },
      ),
    );
    await press(tester, Remote.right, times: 5);
    expect(focusedLabel(), '1');
    set(() => loaded = true);
    await settleTv(tester);
    await press(tester, Remote.right);
    expect(focusedLabel(), '2');
    await press(tester, Remote.right, times: 2);
    expect(focusedLabel(), 'See all');
    // More tiles, and it is still the one focused.
    set(() => loaded = false);
    await settleTv(tester);
    expect(focusedLabel(), 'See all');
  });

  testWidgets('other inputs keep the action in the header', (tester) async {
    for (final input in [InputMode.touch, InputMode.pointer]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildSentorrTheme(Brightness.dark, input: input),
          home: AdaptiveScope(
            input: input,
            child: Scaffold(
              body: _shelf('b', count: 2, action: _button('See all')),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(SectionHeader),
          matching: find.text('See all'),
        ),
        findsOneWidget,
      );
      expect(find.text('See all'), findsOneWidget);
    }
  });

  testWidgets('focus follows its tile as others come, go and move', (
    tester,
  ) async {
    late StateSetter set;
    var items = ['p', 'q', 'r', 's'];
    await pumpTv(
      tester,
      StatefulBuilder(
        builder: (_, setState) {
          set = setState;
          return _page([
            _button('top'),
            InitialFocus(child: _shelf('a', items: items)),
          ]);
        },
      ),
    );
    await press(tester, Remote.right);
    expect(focusedLabel(), 'q');

    set(() => items = ['new', 'p', 'q', 'r', 's']);
    await settleTv(tester);
    expect(focusedLabel(), 'q');
    await press(tester, Remote.right);
    expect(focusedLabel(), 'r');

    set(() => items = ['r', 's', 'q', 'new', 'p']);
    await settleTv(tester);
    expect(focusedLabel(), 'r');

    // Gone: its neighbour, not whatever was focused before the row.
    set(() => items = ['s', 'q', 'new', 'p']);
    await settleTv(tester);
    expect(focusedLabel(), 's');
    expectFocusVisible();
    await press(tester, Remote.right);
    expect(focusedLabel(), 'q');
  });

  testWidgets('focus follows a tile pushed out of view', (tester) async {
    late StateSetter set;
    var items = [for (var i = 0; i < 5; i++) 'old $i'];
    await pumpTv(
      tester,
      StatefulBuilder(
        builder: (_, setState) {
          set = setState;
          return _page([InitialFocus(child: _shelf('a', items: items))]);
        },
      ),
    );
    await press(tester, Remote.right);
    set(() => items = [for (var i = 0; i < 20; i++) 'new $i', ...items]);
    await settleTv(tester);
    expect(focusedLabel(), 'old 1');
    expectFocusVisible();
  });

  testWidgets('a focused tile is not clipped and shifts no layout', (
    tester,
  ) async {
    await pumpTv(tester, _page([InitialFocus(child: _shelf('a'))]));
    final list = tester.getRect(find.byType(ListView));
    final tile = tester.getRect(
      find.byWidgetPredicate(
        (w) => w is Interactive && w.semanticLabel == 'a 0',
      ),
    );
    final reach = SentorrFocusStyle.tenFoot.reach;
    expect(tile.top - list.top, greaterThanOrEqualTo(reach));
    expect(list.bottom - tile.bottom, greaterThanOrEqualTo(reach));
    expect(tile.left - list.left, greaterThanOrEqualTo(reach));
    expect(tile.size, const Size(160, 240));
  });
}
