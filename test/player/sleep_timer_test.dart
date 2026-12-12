import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/player/sleep_timer.dart';

void main() {
  test('player ownership retains timer after settings closes and releases it on exit', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final player = container.listen(sleepTimerProvider, (_, _) {});
    final settings = container.listen(sleepTimerProvider, (_, _) {});
    container.read(sleepTimerProvider.notifier).endOfItem();
    settings.close();
    await container.pump();
    expect(container.read(sleepTimerProvider)?.endOfItem, true);
    player.close();
    await container.pump();
    expect(container.read(sleepTimerProvider), null);
  });

  expiryHoldsAutoplay();
}

void expiryHoldsAutoplay() {
  test('running out holds autoplay of what loads next until Play', () async {
    var pauses = 0;
    final playing = StreamController<bool>.broadcast(sync: true);
    final container = ProviderContainer(
      overrides: [
        sleepTargetProvider.overrideWithValue((
          pause: () async => pauses++,
          playing: playing.stream,
        )),
      ],
    );
    addTearDown(container.dispose);
    container.listen(sleepTimerProvider, (_, _) {});
    final timer = container.read(sleepTimerProvider.notifier);
    timer.set(const Duration(milliseconds: 1));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(pauses, 1);
    expect(container.read(sleepTimerProvider), isNull);
    // The next episode finishes loading: it must not start on its own.
    expect(timer.holdsAutoplay, isTrue);
    playing.add(false);
    expect(timer.holdsAutoplay, isTrue);
    // The viewer presses Play.
    playing.add(true);
    expect(timer.holdsAutoplay, isFalse);
  });
}
