import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/ui/components/back_gesture.dart';
import 'package:sentorr/ui/components/cards/episode_row.dart';
import 'package:sentorr/ui/components/selection/selection.dart';
import 'package:sentorr/ui/components/selection/selection_host.dart';
import 'package:sentorr/ui/components/selection/selection_item.dart';
import 'package:sentorr/ui/shared/theme/theme.dart';

void main() {
  late List<String> played;
  late Set<String> ran;
  late bool answer;
  setUp(() {
    played = [];
    ran = {};
    answer = true;
  });

  Future<void> pump(
    WidgetTester tester, {
    List<String> ids = const ['a', 'b', 'c', 'd'],
    Object group = 1,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: buildSentorrTheme(Brightness.dark),
          home: Scaffold(
            body: BackGesture(
              child: SelectionHost(
                child: SelectionSource(
                  group: group,
                  // The last shown cannot be selected.
                  ids: ids.take(ids.length - 1).toList(),
                  actions: (_, picked) => [
                    SelectionAction(
                      'Act',
                      icon: Icons.bolt,
                      run: (_) async {
                        ran = picked;
                        return answer;
                      },
                    ),
                  ],
                  child: Column(
                    children: [
                      const SelectButton(),
                      for (final id in ids)
                        EpisodeRow(
                          key: ValueKey(id),
                          selectionId: id,
                          name: 'Row $id',
                          meta: const [],
                          artwork: const SizedBox(),
                          semanticLabel: 'Play $id',
                          compact: true,
                          onTap: () => played.add(id),
                          trailing: IconButton(
                            icon: const Icon(Icons.download),
                            onPressed: () => played.add('button $id'),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder row(String id) => find.byKey(ValueKey(id));
  int marked(WidgetTester tester) => tester
      .widgetList<SelectionMark>(find.byType(SelectionMark))
      .where((m) => m.selected)
      .length;

  testWidgets('Select turns taps into choices, and actions get them', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(row('a'));
    expect(played, ['a']);
    await tester.tap(find.byTooltip('Select'));
    await tester.pumpAndSettle();
    expect(find.text('Nothing selected'), findsOneWidget);
    expect(find.text('Act'), findsNothing);
    await tester.tap(row('a'));
    // A row's own button is out of the way.
    await tester.tap(find.byIcon(Icons.download).at(1), warnIfMissed: false);
    // Neither plays nor joins: it can't be selected.
    await tester.tap(row('d'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(played, ['a']);
    expect(find.text('2 selected'), findsOneWidget);
    expect(marked(tester), 2);
    expect(find.text('Now playing'), findsNothing);
    answer = false;
    await tester.tap(find.text('Act'));
    await tester.pumpAndSettle();
    // Thought better of it: still selected.
    expect(find.text('2 selected'), findsOneWidget);
    answer = true;
    await tester.tap(find.text('Act'));
    await tester.pumpAndSettle();
    expect(ran, {'a', 'b'});
    expect(find.byType(SelectionMark), findsNothing);
    await tester.tap(row('b'));
    expect(played, ['a', 'b']);
  });

  testWidgets('a modifier click starts, Shift takes the range', (tester) async {
    await pump(tester);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.tap(row('a'), kind: PointerDeviceKind.mouse);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await tester.pumpAndSettle();
    expect(find.text('1 selected'), findsOneWidget);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.tap(row('c'), kind: PointerDeviceKind.mouse);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pumpAndSettle();
    expect(find.text('3 selected'), findsOneWidget);
    expect(played, isEmpty);
    await tester.tap(find.text('Select none'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Select all'));
    await tester.pumpAndSettle();
    expect(find.text('3 selected'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  testWidgets('a long press on touch starts', (tester) async {
    await pump(tester);
    await tester.longPress(row('b'));
    await tester.pumpAndSettle();
    expect(find.text('1 selected'), findsOneWidget);
    expect(played, isEmpty);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('Escape ends selecting', (tester) async {
    await pump(tester);
    await tester.tap(find.byTooltip('Select'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Nothing selected'), findsNothing);
    expect(find.byTooltip('Select'), findsOneWidget);
  });

  testWidgets('items gone leave the selection, another group ends it', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.byTooltip('Select'));
    await tester.pumpAndSettle();
    await tester.tap(row('a'));
    await tester.tap(row('b'));
    await pump(tester, ids: ['b', 'c', 'd']);
    expect(find.text('1 selected'), findsOneWidget);
    await pump(tester, ids: ['c', 'd']);
    expect(find.byType(SelectionMark), findsNothing);
    await tester.tap(find.byTooltip('Select'));
    await tester.pumpAndSettle();
    await pump(tester, ids: ['c', 'd'], group: 2);
    expect(find.byType(SelectionMark), findsNothing);
  });

  testWidgets('keys select a row, and Right goes on to the actions', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.byTooltip('Select'));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    while (FocusManager.instance.primaryFocus?.context
            ?.findAncestorWidgetOfExactType<SelectionItem>() ==
        null) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('1 selected'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(ran, hasLength(1));
    // Back on the row it came from.
    expect(
      FocusManager.instance.primaryFocus?.context
          ?.findAncestorWidgetOfExactType<SelectionItem>(),
      isNotNull,
    );
  });
}
