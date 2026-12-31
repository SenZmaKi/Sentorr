import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/imdb/models.dart';
import 'package:sentorr/ui/components/app_shell.dart';
import 'package:sentorr/ui/components/buttons.dart';
import 'package:sentorr/ui/components/remote/remote.dart';
import 'package:sentorr/ui/components/shelf.dart';
import 'package:sentorr/ui/components/side_nav.dart';
import 'package:sentorr/ui/shared/title_route.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../support/tv.dart';

SButton _button(String label, [VoidCallback? onTap]) =>
    SButton(label: label, onPressed: onTap ?? () {});

/// Shows nothing until told to [load].
class _Late extends StatefulWidget {
  const _Late({super.key, required this.child});

  final Widget child;

  @override
  State<_Late> createState() => _LateState();
}

class _LateState extends State<_Late> {
  bool _loaded = false;
  void load() => setState(() => _loaded = true);

  @override
  Widget build(BuildContext context) =>
      _loaded ? widget.child : const SizedBox();
}

/// Its row, to be changed while something covers it.
final _items = ValueNotifier(['a', 'b', 'c', 'd']);

class _Home extends ConsumerWidget {
  const _Home();

  @override
  Widget build(BuildContext context, WidgetRef ref) => Padding(
    padding: const EdgeInsets.all(24),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InitialFocus(child: _button('Play')),
        ValueListenableBuilder(
          valueListenable: _items,
          builder: (_, items, _) => Shelf(
            icon: Icons.movie_outlined,
            title: 'Row',
            tileWidth: 160,
            tileHeight: 200,
            artworkHeight: 200,
            gutter: 0,
            itemCount: items.length,
            itemId: (i) => items[i],
            itemBuilder: (_, i) => _button(
              items[i],
              () => ref.openTitle(ImdbTitle(id: 'tt1', title: 'Movie')),
            ),
          ),
        ),
      ],
    ),
  );
}

Future<ProviderContainer> _shell(
  WidgetTester tester, {
  Widget? lists,
  bool reduceMotion = false,
}) async {
  _items.value = ['a', 'b', 'c', 'd'];
  final container = ProviderContainer();
  addTearDown(container.dispose);
  await pumpTv(
    tester,
    AppShell(
      pages: {
        AppDestination.home: const _Home(),
        AppDestination.search: Center(child: _button('No first focus')),
        AppDestination.lists:
            lists ?? Center(child: InitialFocus(child: _button('First list'))),
      },
      titlePage: (_) => Center(child: InitialFocus(child: _button('Watch'))),
      personPage: (_) => const SizedBox(),
    ),
    container: container,
    page: false,
    reduceMotion: reduceMotion,
  );
  return container;
}

void main() {
  group('first focus', () {
    testWidgets('waits for content that loads late', (tester) async {
      final key = GlobalKey<_LateState>();
      await pumpTv(
        tester,
        _Late(
          key: key,
          child: InitialFocus(child: _button('Play')),
        ),
      );
      expect(focusedLabel(), isNull);
      await tester.pump(const Duration(seconds: 5));
      key.currentState!.load();
      await settleTv(tester);
      expect(focusedLabel(), 'Play');
    });

    testWidgets('moves on from a loading state, unless the viewer did', (
      tester,
    ) async {
      for (final moved in [false, true]) {
        final key = GlobalKey<_LateState>();
        await pumpTv(
          tester,
          Column(
            key: UniqueKey(),
            children: [
              InitialFocus(child: _button('Back')),
              _button('Share'),
              _Late(
                key: key,
                child: InitialFocus(child: _button('Play')),
              ),
            ],
          ),
        );
        expect(focusedLabel(), 'Back');
        if (moved) await press(tester, Remote.down);
        key.currentState!.load();
        await settleTv(tester);
        expect(focusedLabel(), moved ? 'Share' : 'Play');
      }
    });

    testWidgets('a control that turns off while focused keeps it', (
      tester,
    ) async {
      late StateSetter set;
      var busy = false;
      await pumpTv(
        tester,
        StatefulBuilder(
          builder: (_, setState) {
            set = setState;
            return Column(
              children: [
                InitialFocus(
                  child: SButton(label: 'Go', loading: busy, onPressed: () {}),
                ),
                _button('Next'),
              ],
            );
          },
        ),
      );
      set(() => busy = true);
      await settleTv(tester);
      expect(focusedLabel(), 'Go, busy');
      await press(tester, Remote.down);
      expect(focusedLabel(), 'Next');
      await press(tester, Remote.up);
      expect(focusedLabel(), 'Next', reason: 'off, it takes no new focus');
    });
  });

  group('in the shell', () {
    testWidgets('Left goes to the current destination and Right comes back', (
      tester,
    ) async {
      await _shell(tester);
      expect(focusedLabel(), 'Play');
      await press(tester, Remote.down);
      await press(tester, Remote.right, times: 2);
      expect(focusedLabel(), 'c');
      await press(tester, Remote.left, times: 2);
      expect(focusedLabel(), 'a');
      await press(tester, Remote.left);
      expect(focusedLabel(), 'Home');
      await press(tester, Remote.down);
      expect(focusedLabel(), 'Search');
      await press(tester, Remote.right);
      expect(focusedLabel(), 'a');
    });

    testWidgets('a destination takes focus once chosen, however late', (
      tester,
    ) async {
      final key = GlobalKey<_LateState>();
      await _shell(
        tester,
        lists: _Late(
          key: key,
          child: InitialFocus(child: _button('Later')),
        ),
      );
      await press(tester, Remote.left);
      await press(tester, Remote.down, times: 2);
      await press(tester, Remote.select);
      expect(focusedLabel(), 'Lists', reason: 'nothing to go to yet');
      key.currentState!.load();
      await settleTv(tester);
      expect(focusedLabel(), 'Later');

      // Back to Home, where it was left.
      await press(tester, Remote.left);
      expect(focusedLabel(), 'Lists');
      await tester.binding.handlePopRoute();
      await settleTv(tester);
      expect(focusedLabel(), 'Lists', reason: 'the viewer is on the rail');
      await press(tester, Remote.right);
      expect(focusedLabel(), 'Play');
    });

    testWidgets('a late page leaves alone a viewer moving along the rail', (
      tester,
    ) async {
      final key = GlobalKey<_LateState>();
      await _shell(
        tester,
        lists: _Late(
          key: key,
          child: InitialFocus(child: _button('Later')),
        ),
      );
      await press(tester, Remote.left);
      await press(tester, Remote.down, times: 2);
      await press(tester, Remote.select);
      await press(tester, Remote.down);
      key.currentState!.load();
      await settleTv(tester);
      expect(focusedLabel(), 'Downloads');
      await press(tester, Remote.right);
      expect(focusedLabel(), 'Later');
    });

    testWidgets('Right enters a page that names no first focus', (
      tester,
    ) async {
      final container = await _shell(tester);
      container.read(appDestinationProvider.notifier).go(AppDestination.search);
      await settleTv(tester);
      await press(tester, Remote.right);
      expect(focusedLabel(), 'No first focus');
    });

    for (final still in [false, true]) {
      testWidgets(
        'Back from a page returns to its tile${still ? ' without motion' : ''}',
        (tester) async {
          await _shell(tester, reduceMotion: still);
          await press(tester, Remote.down);
          await press(tester, Remote.right);
          await press(tester, Remote.select);
          expect(focusedLabel(), 'Watch');
          await tester.binding.handlePopRoute();
          await settleTv(tester);
          expect(focusedLabel(), 'b');
        },
      );
    }

    testWidgets('and to its neighbour when that tile is gone', (tester) async {
      await _shell(tester);
      await press(tester, Remote.down);
      await press(tester, Remote.right);
      await press(tester, Remote.select);
      _items.value = ['a', 'c', 'd'];
      await settleTv(tester);
      await tester.binding.handlePopRoute();
      await settleTv(tester);
      expect(focusedLabel(), 'c');

      await press(tester, Remote.select);
      _items.value = [];
      await settleTv(tester);
      await tester.binding.handlePopRoute();
      await settleTv(tester);
      expect(focusedLabel(), 'Play');
    });

    testWidgets('all of it is in reach, clear of the edges', (tester) async {
      await _shell(tester);
      await expectRemoteReachesAll(tester);
      final safe = Rect.fromLTRB(48, 27, tvSize.width - 48, tvSize.height - 27);
      for (final finder in [
        find.byType(SButton).hitTestable(),
        find.descendant(of: find.byType(SideNav), matching: find.byType(Text)),
      ]) {
        for (final element in finder.evaluate()) {
          final rect = tester.getRect(find.byWidget(element.widget));
          expect(rect.expandToInclude(safe), safe, reason: '$element');
        }
      }
    });
  });
}
