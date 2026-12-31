import 'package:flutter/foundation.dart';

import '../../sync/link/link.dart';
import '../../sync/session/shared_session.dart';
import '../cache_ranges.dart';
import '../playback_controls.dart';
import '../session.dart';
import '../stream/stream_status.dart';
import 'linked_playback.dart';
import 'linked_position.dart';
import 'linked_session.dart';
import 'prediction.dart';

/// Playback on another device as it shows here: what that device says of
/// itself, under what the viewer asked for since.
class LinkedValues {
  LinkedValues(this.at, this._hub) : device = ValueNotifier(at.device) {
    _readClock();
    show();
  }

  final LinkHub _hub;
  LinkedPlayback at;
  bool isDisposed = false;

  /// What shows: the device's session, or the item it was asked to move to.
  late SharedSession shown;

  /// Where it plays, and whether it can be reached.
  final ValueNotifier<LinkedDevice> device;

  late final askedPlaying = Prediction<bool>(show);

  /// On this device's clock, unlike a session's.
  late final askedAnchor = Prediction<PositionAnchor>(show);
  late final askedSpeed = Prediction<double>(show);
  late final askedVolume = Prediction<double>(show);
  late final askedItem = Prediction<String>(show);
  late final askedRetrying = Prediction<bool>(show);
  late final askedResolving = Prediction<bool>(show);
  late final askedAudio = Prediction<String>(show);
  late final askedCaptionsOn = Prediction<bool>(show);
  late final askedCaption = Prediction<String>(show);
  late final askedAudioDelay = Prediction<Duration>(show);
  late final askedCaptionDelay = Prediction<Duration>(show);

  /// Those that mean nothing once another item is on.
  late final _ofItem = [
    askedAnchor,
    askedRetrying,
    askedResolving,
    askedAudio,
    askedCaptionsOn,
    askedCaption,
    askedAudioDelay,
    askedCaptionDelay,
  ];
  late final _all = [
    askedPlaying,
    askedSpeed,
    askedVolume,
    askedItem,
    ..._ofItem,
  ];

  /// Added to this device's clock for the other's. The last one known, as it
  /// goes with the link.
  Duration? _offset;

  /// When the anchor in use came, for as long as there is no [_offset].
  late Duration _anchorCame = _hub.now;

  /// The last level that could be heard, which unmuting probably returns to.
  double audible = 100;

  final ValueNotifier<PlayerSession?> session = ValueNotifier(null);
  final ValueNotifier<StreamStatus?> status = ValueNotifier(null);
  final ValueNotifier<bool> playing = ValueNotifier(false);
  final ValueNotifier<bool> running = ValueNotifier(false);
  final ValueNotifier<bool> buffering = ValueNotifier(false);
  final ValueNotifier<bool> completed = ValueNotifier(false);
  late final LinkedPosition position = LinkedPosition(
    _position,
    moves: () => !isDisposed && (askedAnchor.value ?? shown.anchor).rate > 0,
  );
  final ValueNotifier<Duration> duration = ValueNotifier(Duration.zero);
  final ValueNotifier<List<TimelineSpan>> buffered = ValueNotifier(const []);
  final ValueNotifier<double> speed = ValueNotifier(1);
  final ValueNotifier<double> volume = ValueNotifier(100);
  final ValueNotifier<PlaybackTracks> tracks = ValueNotifier(
    const PlaybackTracks(),
  );
  final ValueNotifier<PlaybackCaptions> captions = ValueNotifier(
    const PlaybackCaptions(),
  );
  final ValueNotifier<PlaybackDelays> delays = ValueNotifier((
    audio: Duration.zero,
    captions: Duration.zero,
    remembered: false,
  ));

  /// The device said something new, or went out of reach.
  void update(LinkedPlayback at) {
    final before = this.at.session, now = at.session;
    this.at = at;
    _readClock();
    if (before.id != now.id || before.epoch != now.epoch) {
      for (final p in _all) {
        p.forget();
      }
    }
    final a = before.anchor, b = now.anchor;
    if (a.at != b.at || a.position != b.position || a.rate != b.rate) {
      _anchorCame = _hub.now;
    }
    show();
  }

  void _readClock() =>
      _offset = _hub.links[at.deviceId]?.clockOffset ?? _offset;

  SharedSession showing() {
    final s = at.session;
    final wanted = askedItem.value;
    final index = wanted == null || wanted == s.item.id
        ? -1
        : s.items.indexWhere((i) => i.id == wanted);
    if (index >= 0) return opening(s, index);
    return askedRetrying.holds
        ? opening(s, s.index, from: s.anchor.position)
        : s;
  }

  /// Works every value out again. Those listening hear only of changes.
  void show() {
    if (isDisposed) return;
    final before = session.value;
    var s = showing();
    if (before != null && before.current?.id != s.item.id) {
      for (final p in _ofItem) {
        p.forget();
      }
      s = showing();
    }
    final resolving = askedResolving.holds;
    if (before == null ||
        before.resolving != resolving ||
        !sameQueue(shown, s)) {
      // First, as those told of the session may ask for the rest at once.
      shown = s;
      session.value = linkedPlayerSession(s, resolving: resolving);
    }
    shown = s;
    device.value = at.device;
    final over =
        s.status == SessionStatus.ended || s.status == SessionStatus.failed;
    playing.value = askedPlaying.value ?? (s.wanted && !over);
    running.value = switch (askedPlaying.value) {
      final asked? => asked && isOpen,
      null => s.wanted && isOpen && s.status != SessionStatus.paused,
    };
    buffering.value =
        s.status == SessionStatus.buffering ||
        s.status == SessionStatus.preparing;
    // A seek back from the end is under way.
    completed.value = s.status == SessionStatus.ended && !askedAnchor.holds;
    if (status.value?.stage != linkedStreamStatus(s).stage ||
        status.value?.problem != linkedStreamStatus(s).problem) {
      status.value = linkedStreamStatus(s);
    }
    duration.value = s.duration;
    if (!listEquals(buffered.value, s.buffered)) buffered.value = s.buffered;
    speed.value = askedSpeed.value ?? s.speed;
    volume.value = askedVolume.value ?? s.volume;
    if (volume.value > 0) audible = volume.value;
    tracks.value = choosing(
      s.tracks,
      s.captions,
      audio: askedAudio.value,
      caption: askedCaption.value,
    );
    captions.value = captioning(
      s.captions,
      enabled: askedCaptionsOn.value,
      chosen: askedCaption.value,
    );
    delays.value = (
      audio: askedAudioDelay.value ?? s.delays.audio,
      captions: askedCaptionDelay.value ?? s.delays.captions,
      remembered: s.delays.remembered,
    );
    position.changed();
  }

  /// Media is open there, rather than on its way, over or failed.
  bool get isOpen => switch (shown.status) {
    SessionStatus.playing ||
    SessionStatus.paused ||
    SessionStatus.buffering => true,
    SessionStatus.preparing ||
    SessionStatus.ended ||
    SessionStatus.failed => false,
  };

  Duration _position() {
    final anchor = shown.anchor, now = _hub.now;
    final at = switch ((askedAnchor.value, _offset)) {
      (final asked?, _) => asked.positionAt(now),
      (null, final offset?) => anchor.positionAt(now + offset),
      // Taken to be as old as its arrival, which is close.
      (null, null) => anchor.positionAt(anchor.at + (now - _anchorCame)),
    };
    final end = shown.duration;
    return end > Duration.zero && at > end ? end : at;
  }

  /// The values stay, for a page still fading out.
  void dispose() {
    for (final p in _all) {
      p.forget();
    }
    isDisposed = true;
    session.value = null;
    position.changed();
  }
}
