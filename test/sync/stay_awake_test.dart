import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/sync/stay_awake.dart';

void main() {
  testWidgets('it stays awake while another device plays from it', (
    tester,
  ) async {
    final reading = ValueNotifier(0);
    var here = false;
    final set = <bool>[];
    final awake = StayAwake(
      reading,
      playsHere: () => here,
      set: (on) async => set.add(on),
    );
    reading.value = 1;
    expect(set, [true]);
    // Its own player closing lets the screen sleep, so it is asked again.
    await tester.pump(const Duration(seconds: 15));
    expect(set, [true, true]);
    // Between two parts of the file.
    reading.value = 0;
    await tester.pump(const Duration(seconds: 10));
    reading.value = 1;
    await tester.pump(const Duration(seconds: 60));
    expect(set, everyElement(isTrue));
    reading.value = 0;
    await tester.pump(const Duration(seconds: 31));
    expect(set.last, isFalse);

    // What plays here keeps it awake by itself.
    set.clear();
    here = true;
    reading.value = 1;
    reading.value = 0;
    await tester.pump(const Duration(seconds: 31));
    expect(set, everyElement(isTrue));
    awake.dispose();
    reading.dispose();
  });
}
