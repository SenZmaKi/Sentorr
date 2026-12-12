import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import 'engine.dart';

/// An armed sleep timer: a fixed time, or the end of the current item.
class SleepTimer {
  const SleepTimer.after(Duration this.duration, this.endsAt)
    : endOfItem = false;
  const SleepTimer.endOfItem()
    : duration = null,
      endsAt = null,
      endOfItem = true;

  final Duration? duration;
  final DateTime? endsAt;
  final bool endOfItem;
}

/// What the timer pauses, and whether it plays again; the open player's.
typedef SleepTarget = ({Future<void> Function() pause, Stream<bool> playing});

final sleepTargetProvider = Provider.autoDispose<SleepTarget>((ref) {
  final player = ref.watch(playbackEngineProvider).player;
  return (pause: player.pause, playing: player.stream.playing);
});

/// Pauses playback when the timer runs out. Lives with the player page.
final sleepTimerProvider =
    NotifierProvider.autoDispose<SleepTimerNotifier, SleepTimer?>(
      SleepTimerNotifier.new,
    );

class SleepTimerNotifier extends Notifier<SleepTimer?> {
  Timer? _timer;
  StreamSubscription<bool>? _resumed;
  bool _holding = false;

  /// After the timer ran out, until the viewer presses Play: an item that
  /// finishes loading meanwhile, e.g. the next episode, stays paused.
  bool get holdsAutoplay => _holding;

  @override
  SleepTimer? build() {
    ref.onDispose(() {
      _timer?.cancel();
      _resumed?.cancel();
    });
    return null;
  }

  void set(Duration duration) {
    _timer?.cancel();
    _timer = Timer(duration, _expire);
    state = SleepTimer.after(duration, DateTime.now().add(duration));
  }

  void endOfItem() {
    _timer?.cancel();
    state = const SleepTimer.endOfItem();
  }

  void cancel() {
    _timer?.cancel();
    state = null;
  }

  /// Called when an item finishes; true when the timer claims it, so the
  /// next item does not autoplay.
  bool consumeEndOfItem() {
    if (state?.endOfItem != true) return false;
    state = null;
    return true;
  }

  void _expire() {
    state = null;
    _holding = true;
    final log = Logger('sentorr.player.sleep');
    log.info('Sleep timer ran out; pausing until Play is pressed');
    final target = ref.read(sleepTargetProvider);
    unawaited(
      target
          .pause()
          .catchError(
            (Object error, StackTrace stack) =>
                log.warning('Sleep timer could not pause', error, stack),
          )
          .whenComplete(() {
            if (!ref.mounted || !_holding) return;
            // Only playing after the pause took hold is the viewer's own.
            _resumed?.cancel();
            _resumed = target.playing.where((playing) => playing).listen((_) {
              _holding = false;
              _resumed?.cancel();
              _resumed = null;
            });
          }),
    );
  }
}
