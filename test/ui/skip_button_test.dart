import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/skip/models.dart';
import 'package:sentorr/ui/pages/player/skip_button.dart';
import 'package:sentorr/ui/shared/theme/theme.dart';

void main() {
  Future<List<String>> pump(
    WidgetTester tester, {
    Duration? autoDelay = const Duration(seconds: 3),
    bool paused = false,
  }) async {
    final events = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: buildSentorrTheme(Brightness.dark),
        home: Scaffold(
          body: Center(
            child: SkipButton(
              kind: SegmentKind.intro,
              autoDelay: autoDelay,
              paused: paused,
              onSkip: () => events.add('skip'),
              onWatch: () => events.add('watch'),
            ),
          ),
        ),
      ),
    );
    return events;
  }

  testWidgets('counts down, then skips on its own', (tester) async {
    final events = await pump(tester);
    expect(find.text('Skip intro in 3'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('Skip intro in 1'), findsOneWidget);
    expect(events, isEmpty);
    await tester.pump(const Duration(milliseconds: 1100));
    expect(events, ['skip']);
  });

  testWidgets('holds while paused', (tester) async {
    final events = await pump(tester, paused: true);
    await tester.pump(const Duration(seconds: 5));
    expect(events, isEmpty);
    expect(find.text('Skip intro'), findsOneWidget);
  });

  testWidgets('watching the intro is one tap away', (tester) async {
    final events = await pump(tester);
    await tester.tap(find.byTooltip('Watch intro'));
    expect(events, ['watch']);
    await tester.pump(const Duration(seconds: 4));
    expect(events, ['watch']);
  });

  testWidgets('disabling auto-skip stops an active countdown', (tester) async {
    final events = await pump(tester);
    await tester.pump(const Duration(seconds: 1));
    final updated = await pump(tester, autoDelay: null);
    await tester.pump(const Duration(seconds: 5));
    expect(events, isEmpty);
    expect(updated, isEmpty);
  });

  testWidgets('enabling auto-skip starts a fresh countdown', (tester) async {
    await pump(tester, autoDelay: null);
    final events = await pump(tester);
    await tester.pump(const Duration(milliseconds: 3100));
    expect(events, ['skip']);
  });

  testWidgets('a manual skip cannot fire again during its outgoing fade', (
    tester,
  ) async {
    final events = await pump(tester);
    await tester.tap(find.text('Skip intro in 3'));
    await tester.pump(const Duration(seconds: 4));
    expect(events, ['skip']);
  });

  testWidgets('without auto-skip it only offers the button', (tester) async {
    final events = await pump(tester, autoDelay: null);
    await tester.pump(const Duration(seconds: 10));
    expect(events, isEmpty);
    expect(find.byTooltip('Watch intro'), findsNothing);
    await tester.tap(find.text('Skip intro'));
    expect(events, ['skip']);
  });
}
