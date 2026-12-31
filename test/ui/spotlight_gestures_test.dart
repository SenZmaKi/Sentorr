import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/ui/pages/home/spotlight_gestures.dart';

void main() {
  testWidgets('a slow drag far enough turns the page; a short one does not', (
    tester,
  ) async {
    final swipes = <int>[];
    await tester.pumpWidget(
      SpotlightGestures(
        onTouch: () {},
        onSwipe: swipes.add,
        child: const ColoredBox(color: Color(0xFF000000)),
      ),
    );
    Future<void> drag(double dx) => tester.timedDrag(
      find.byType(ColoredBox),
      Offset(dx, 0),
      const Duration(seconds: 3),
    );
    await drag(-80);
    expect(swipes, isEmpty);
    await drag(-320);
    await drag(320);
    expect(swipes, [1, -1]);
  });
}
