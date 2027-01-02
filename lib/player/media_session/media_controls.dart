import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../shared/android_tv.dart';
import '../../shared/app_lifecycle.dart';
import '../../shared/throttle.dart';
import '../../sync/link/hub.dart';
import '../../sync/link/link.dart';
import '../../sync/session/shared_session.dart';
import '../linked/linked_player.dart';
import '../playback_controls.dart';
import '../session.dart';
import '../volume_ceiling.dart';
import 'artwork.dart';
import 'media_session.dart';
import 'permission.dart';
import 'playback_follower.dart';
import 'playback_state.dart';

final _log = Logger('sentorr.player.media_session');

final mediaSessionProvider = Provider<MediaSession>(
  (_) => MediaSession.instance,
);

/// Bootstrap starts it on Android.
final mediaControlsProvider = Provider<MediaControls>((ref) {
  final controls = MediaControls(ref);
  ref.onDispose(controls.dispose);
  return controls;
});

/// Puts playback in the system's controls, such as the lock screen, and does
/// what is pressed there. Playback here comes first, then what this phone
/// controls on another device, whether or not its player is open.
///
/// It follows a player already open and never opens one. A television is left
/// out: it has no lock screen, and its remote reaches the player directly.
class MediaControls {
  MediaControls(this._ref) : _session = _ref.read(mediaSessionProvider);

  /// How long nothing may play before the controls go. Playback moving
  /// between devices, or a new player, takes a moment to say what it is.
  static const gap = Duration(seconds: 1);

  /// How long a pause keeps the controls, and with them the app's service,
  /// once the app is out of sight: long enough for dinner. They return with
  /// the app.
  static const pauseLimit = Duration(minutes: 30);

  /// Android drops notification updates that come faster than this.
  static const interval = Duration(milliseconds: 250);

  final Ref _ref;
  final MediaSession _session;
  final _subscriptions = <ProviderSubscription<Object?>>[];
  StreamSubscription<MediaSessionAction>? _actions;
  late final _open = _ref.read(openLocalControlsProvider);
  late final _artwork = SessionArtwork(
    _ref.read(artworkBytesProvider),
    loaded: _changed,
  );
  late final _throttle = Throttle(interval, _show);

  PlaybackFollower? _follower;
  MediaSessionState? _shown;
  PositionAnchor? _shownAnchor;
  Timer? _leaving, _resting;
  bool _scheduled = false, _again = false, _disposed = false;

  /// Swiped away; nothing shows until the app is opened again.
  bool _dismissed = false;

  Duration get _now => _ref.read(linkHubProvider).now;

  /// Android starts the service that holds the controls only then.
  bool get _visible => switch (_ref.read(AppLifecycleNotifier.provider)) {
    AppLifecycleState.resumed || AppLifecycleState.inactive => true,
    _ => false,
  };

  void start() {
    if (_actions != null) return;
    _actions = _session.actions.listen((action) => unawaited(_act(action)));
    _open.addListener(_openChanged);
    // Through the container: this provider's own listeners rest while no
    // widget watches it.
    final container = _ref.container;
    _subscriptions.addAll([
      container.listen(playerSessionProvider, (_, _) => _retarget()),
      container.listen(linkedControlsProvider, (_, _) => _retarget()),
      // A seek there changes only this.
      container.listen(linkedPlaybackProvider, (_, _) => _changed()),
      container.listen<AppLifecycleState>(
        AppLifecycleNotifier.provider,
        (_, state) => _lifecycleChanged(state),
      ),
    ]);
    _retarget();
  }

  void _openChanged() => scheduleMicrotask(() {
    if (!_disposed) _retarget();
  });

  void _lifecycleChanged(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _dismissed = false;
    unawaited(
      _ref
          .read(controlsPromptProvider)
          .lifecycleChanged(state, showing: _shown != null),
    );
    _changed();
  }

  /// A player here is on its way once its session is, before there are
  /// controls for it.
  void _retarget() {
    final here = _ref.read(playerSessionProvider) != null;
    final controls = here ? _open.value : _ref.read(linkedControlsProvider);
    if (!identical(controls, _follower?.controls)) {
      _follower?.dispose();
      _follower = controls == null
          ? null
          : PlaybackFollower(controls, () => _now, _changed);
    }
    _changed();
  }

  /// Several values often change together; they are read once all have.
  void _changed() {
    if (_scheduled || _disposed) return;
    _scheduled = true;
    scheduleMicrotask(() {
      _scheduled = false;
      if (!_disposed) _throttle();
    });
  }

  bool _show() {
    final follower = _follower;
    final playback = isAndroidTv ? null : follower?.read();
    if (playback == null) {
      if (_shown != null) _leaving ??= Timer(gap, () => _clear('ended'));
      return false;
    }
    _leaving?.cancel();
    _leaving = null;
    final linked = follower!.linked;
    final item = playback.item, queue = follower.controls.session.value?.queue;
    final state = mediaSessionState(
      playback,
      now: _now,
      hasNext: queue?.next != null || queue?.canExtend == true,
      artwork: _artwork.of(item),
      device: linked?.device.value,
      ceiling: linked == null
          ? VolumeCeiling.normal
          : follower.ceiling.at(playback.volume),
    );
    final paused = state.status == MediaSessionStatus.paused;
    _rest(paused);
    if (_shown == null) {
      if (_dismissed || !_visible) return false;
      // Restored at launch, say: nothing to control until it is played.
      if (paused && linked == null) return false;
      _log.info(
        'Showing media controls for $item'
        '${linked == null ? '' : ' on ${linked.device.value.name}'}',
      );
    } else if (!_again &&
        identical(playback.anchor, _shownAnchor) &&
        sameMediaState(state, _shown!)) {
      return false;
    }
    _again = false;
    _shown = state;
    _shownAnchor = playback.anchor;
    unawaited(_session.update(state));
    return true;
  }

  void _rest(bool paused) {
    if (_shown == null || !paused || _visible) {
      _resting?.cancel();
      _resting = null;
    } else {
      _resting ??= Timer(pauseLimit, () => _clear('paused for long'));
    }
  }

  void _clear(String reason) {
    _forget();
    _log.info('Media controls removed: $reason');
    unawaited(_session.clear());
  }

  void _forget() {
    _leaving?.cancel();
    _resting?.cancel();
    _leaving = _resting = null;
    _shown = null;
    _shownAnchor = null;
    _again = false;
  }

  Future<void> _act(MediaSessionAction action) async {
    if (action is MediaSessionScreenOn) {
      if (_follower?.linked != null) {
        _ref.read(socketHubProvider).wake('the screen is on', probably: true);
      }
      return;
    }
    _log.info('Media controls: ${action.runtimeType}');
    final follower = _follower;
    if (action is MediaSessionDismissed) {
      _forget();
      _dismissed = true;
    }
    if (follower == null) {
      _log.info('Nothing to control');
      return;
    }
    try {
      await _carryOut(action, follower);
    } on Object catch (error, stack) {
      _log.warning('${action.runtimeType} failed', error, stack);
    }
    // The system may show what was asked for, so it hears what came of it
    // even when that is what it was told before.
    if (_shown == null) return;
    _again = true;
    _changed();
  }

  Future<void> _carryOut(MediaSessionAction action, PlaybackFollower follower) {
    final controls = follower.controls;
    switch (action) {
      case MediaSessionPlay():
        _playsOutside(controls);
        return Future.wait([
          // From the end it plays again, as the app's own button does.
          if (controls.completed.value) controls.seek(Duration.zero),
          controls.play(),
        ]);
      case MediaSessionPause():
        return controls.pause();
      case MediaSessionSeek(:final position):
        return follower.seek(position);
      case MediaSessionNext():
        _playsOutside(controls);
        controls.next();
      case MediaSessionPrevious():
        _playsOutside(controls);
        controls.previous();
      case MediaSessionVolume(:final level):
        // The phone's own volume is Android's to change.
        if (follower.linked == null) break;
        return controls.setVolume(
          level.clamp(0, follower.ceiling.at(controls.volume.value)).toDouble(),
        );
      case MediaSessionScreenOn():
        break;
      case MediaSessionStop():
        return _stop(controls);
      case MediaSessionDismissed():
        // Paused rather than closed, so the app reopens where it was.
        if (follower.linked == null) return controls.pause();
        _log.info('Playback goes on on the other device');
    }
    return Future.value();
  }

  /// The player goes with its page, which waits for the app to be seen.
  Future<void> _stop(PlaybackControls controls) async {
    try {
      if (controls.local != null) await controls.pause();
    } finally {
      controls.close();
    }
  }

  void _playsOutside(PlaybackControls controls) {
    if (!_visible) controls.local?.engine.intent.outside = true;
  }

  void dispose() {
    _disposed = true;
    final showing = _shown != null;
    _forget();
    _throttle.cancel();
    _open.removeListener(_openChanged);
    unawaited(_actions?.cancel());
    for (final subscription in _subscriptions) {
      subscription.close();
    }
    _follower?.dispose();
    if (showing) unawaited(_session.clear());
  }
}
