import 'dart:async';

/// Lets queued work started in the background finish.
Future<void> settle() async {
  for (var n = 0; n < 30; n++) {
    await Future<void>.delayed(Duration.zero);
  }
}

/// Waits for background work that also does real I/O, such as restoring
/// saved downloads, which a fixed number of event-loop turns can outrun.
Future<void> settleUntil(bool Function() done) async {
  final watch = Stopwatch()..start();
  while (!done()) {
    if (watch.elapsed > const Duration(seconds: 10)) {
      throw StateError('Background work did not settle');
    }
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
}
