import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/ui/pages/player/shortcuts_dialog.dart';
import 'package:sentorr/ui/shared/theme/theme.dart';

import '../support/viewports.dart';

void main() {
  for (final brightness in [Brightness.dark]) {
    for (final viewport in viewports) {
      final names = brightness == Brightness.dark
          ? {'phone portrait', 'phone landscape small', 'desktop'}
          : {'tablet portrait'};
      if (!names.contains(viewport.name)) continue;
      testWidgets(
        'shortcuts dialog lays out on ${viewport.name} in ${brightness.name}',
        (tester) async {
          useViewport(tester, viewport);
          tester.platformDispatcher.textScaleFactorTestValue =
              viewport.name == 'phone portrait' ? 2 : 1;
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          await tester.pumpWidget(
            withInput(
              viewport,
              MaterialApp(
                theme: buildSentorrTheme(brightness),
                home: Builder(
                  builder: (context) => TextButton(
                    onPressed: () => showPlayerShortcuts(context),
                    child: const Text('open'),
                  ),
                ),
              ),
            ),
          );
          await tester.tap(find.text('open'));
          await tester.pumpAndSettle();
          expect(find.text('Keyboard shortcuts'), findsWidgets);
          expect(tester.takeException(), isNull);
          expect(find.text('Done').hitTestable(), findsOneWidget);
          if (viewport.size.height < 480) {
            final scroll = tester.state<ScrollableState>(
              find.byType(Scrollable).last,
            );
            expect(scroll.position.maxScrollExtent, greaterThan(0));
            await tester.drag(
              find.byType(SingleChildScrollView).last,
              const Offset(0, -150),
            );
            await tester.pumpAndSettle();
            expect(scroll.position.pixels, greaterThan(0));
          }

          await tester.tap(find.text('Done'));
          await tester.pumpAndSettle();
          expect(find.text('Play or pause'), findsNothing);
        },
      );
    }
  }
}
