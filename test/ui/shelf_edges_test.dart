import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/ui/components/shelf.dart';
import 'package:sentorr/ui/shared/theme/theme.dart';

void main() {
  testWidgets('arrows follow tiles added under a still pointer', (
    tester,
  ) async {
    Future<void> show(int count) => tester.pumpWidget(
      MaterialApp(
        theme: buildSentorrTheme(Brightness.dark),
        home: Scaffold(
          body: Shelf(
            icon: Icons.movie_outlined,
            title: 'Row',
            tileWidth: 200,
            tileHeight: 200,
            artworkHeight: 200,
            gutter: 0,
            itemCount: count,
            itemBuilder: (_, i) => Text('$i'),
          ),
        ),
      ),
    );
    await show(2);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: tester.getCenter(find.text('0')));
    addTearDown(mouse.removePointer);
    await tester.pumpAndSettle();
    final forward = find.byIcon(Icons.chevron_right_rounded);
    bool shown() => forward.hitTestable().evaluate().isNotEmpty;
    expect(shown(), isFalse);
    await show(20);
    await tester.pumpAndSettle();
    expect(shown(), isTrue);
  });
}
