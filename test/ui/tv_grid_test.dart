import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/ui/components/grid_cascade.dart';
import 'package:sentorr/ui/components/interactive.dart';
import 'package:sentorr/ui/components/remote/remote.dart';

import '../support/tv.dart';

Widget _button(String label) => Interactive(
  onTap: () {},
  semanticLabel: label,
  builder: (_, _) => SizedBox(width: 120, height: 48, child: Text(label)),
);

/// A page of controls over a lazy grid of [ids], four across.
Widget _page(List<int> ids) {
  final cascade = GridCascade({});
  return CustomScrollView(
    slivers: [
      SliverToBoxAdapter(
        child: Row(children: [_button('Sort'), _button('Filter')]),
      ),
      InitialFocus(
        child: FocusGroup.grid(
          itemCount: ids.length,
          columns: 4,
          child: SliverPadding(
            padding: const EdgeInsets.all(24),
            sliver: SliverGrid.builder(
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 4,
                mainAxisSpacing: 24,
                crossAxisSpacing: 16,
                mainAxisExtent: 300,
              ),
              itemCount: ids.length,
              findChildIndexCallback: (key) {
                final i = ids.indexOf((key as ValueKey).value as int);
                return i < 0 ? null : i;
              },
              itemBuilder: (_, i) => cascade.tile(
                key: ids[i],
                index: i,
                columns: 4,
                child: _button('${ids[i]}'),
              ),
            ),
          ),
        ),
      ),
    ],
  );
}

void main() {
  testWidgets('walks a lazy grid and stops at its edges', (tester) async {
    await pumpTv(tester, _page([for (var i = 0; i < 42; i++) i]));
    expect(focusedLabel(), '0');
    await press(tester, Remote.right, times: 5);
    expect(focusedLabel(), '3', reason: 'does not wrap to the next row');
    await press(tester, Remote.down);
    expect(focusedLabel(), '7');
    expectFocusVisible();
    await press(tester, Remote.down, times: 8, hold: true);
    expect(focusedLabel(), '39');
    expectFocusVisible();
    await press(tester, Remote.down);
    expect(focusedLabel(), '41', reason: 'the last row is short');
    expectFocusVisible();
    await press(tester, Remote.right);
    expect(focusedLabel(), '41');
    await press(tester, Remote.up, times: 10, hold: true);
    expect(focusedLabel(), '1');
    await press(tester, Remote.up);
    expect(focusedLabel(), anyOf('Sort', 'Filter'));
    await press(tester, Remote.down);
    expect(focusedLabel(), '1');
  });

  testWidgets('focus moves to the neighbour of a tile that goes', (
    tester,
  ) async {
    late StateSetter set;
    var ids = [for (var i = 0; i < 10; i++) i];
    await pumpTv(
      tester,
      StatefulBuilder(
        builder: (_, setState) {
          set = setState;
          return _page(ids);
        },
      ),
    );
    await press(tester, Remote.right, times: 2);
    set(() => ids = [...ids]..remove(2));
    await settleTv(tester);
    expect(focusedLabel(), '3');
    set(() => ids = [100, 101, 102, ...ids]);
    await settleTv(tester);
    expect(focusedLabel(), '3');
    expectFocusVisible();
    set(() => ids = [7]);
    await settleTv(tester);
    expect(focusedLabel(), '7');
  });

  testWidgets('everything in it is in reach', (tester) async {
    await pumpTv(tester, _page([for (var i = 0; i < 9; i++) i]));
    await expectRemoteReachesAll(tester);
  });
}
