import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/skip/detect/frames.dart';

const grey = FrameStats(0.9, 0.97), colour = FrameStats(0.1, 0.2);

Duration s(int seconds) => Duration(seconds: seconds);

void main() {
  test('greyness counts black and colourless pixels from BGRA', () {
    // Two pixels: black, then saturated red.
    final bgra = Uint8List.fromList([0, 0, 0, 255, 0, 0, 255, 255]);
    final stats = FrameStats.ofBgra(bgra, 2, 1, 8, step: 1);
    expect(stats.dark, 0.5);
    expect(stats.grey, 0.5);
  });

  test('credits are confirmed after 20 s of grey frames', () {
    final run = GreyRun();
    for (final t in [100, 105, 110, 115]) {
      run.add(s(t), grey);
    }
    expect(run.start, isNull);
    run.add(s(120), grey);
    expect(run.start, s(100));
  });

  test('one coloured frame inside the credits is tolerated', () {
    final run = GreyRun();
    run
      ..add(s(100), grey)
      ..add(s(105), colour)
      ..add(s(110), grey)
      ..add(s(115), grey)
      ..add(s(120), grey);
    expect(run.start, s(100));
  });

  test('a forward seek cannot join unrelated grey frames', () {
    final run = GreyRun()
      ..add(s(100), grey)
      ..add(s(105), grey)
      ..add(s(300), grey);
    expect(run.start, isNull);
    for (final t in [305, 310, 315, 320]) {
      run.add(s(t), grey);
    }
    expect(run.start, s(300));
  });

  test('a backward seek starts a fresh run', () {
    final run = GreyRun()
      ..add(s(300), grey)
      ..add(s(305), grey)
      ..add(s(100), grey);
    for (final t in [105, 110, 115, 120]) {
      run.add(s(t), grey);
    }
    expect(run.start, s(100));
  });

  test('a long coloured stretch starts the run over', () {
    final run = GreyRun();
    run
      ..add(s(100), grey)
      ..add(s(105), colour)
      ..add(s(110), colour)
      ..add(s(115), colour)
      ..add(s(120), grey);
    for (final t in [125, 130, 135, 140]) {
      run.add(s(t), grey);
    }
    expect(run.start, s(120));
  });
}
