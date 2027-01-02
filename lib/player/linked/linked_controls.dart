import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../sync/commands/latest.dart';
import '../../sync/commands/sender.dart';
import '../../sync/link/link.dart';
import '../../sync/session/commands.dart';
import '../../sync/session/shared_session.dart';
import '../cache_ranges.dart';
import '../playback_controls.dart';
import '../session.dart';
import '../stream/stream_status.dart';
import 'linked_playback.dart';
import 'linked_values.dart';

/// Playback on another device, commanded over the link. Whatever is asked
/// shows at once; see `Prediction` for how long.
class LinkedPlaybackControls extends PlaybackControls {
  LinkedPlaybackControls(
    LinkedPlayback playback, {
    required this._hub,
    required this._sender,
    required this._hide,
  }) : _deviceId = playback.deviceId,
       _values = LinkedValues(playback, _hub);

  /// A press that takes longer than this is no longer what the viewer means.
  /// Enough for a phone just picked up to find a dead link and make another.
  static const expires = Duration(seconds: 8);

  final LinkHub _hub;
  final CommandSender _sender;

  /// Puts it out of sight here, for good unless what was asked fails.
  final void Function([Future<CommandResult>? asked]) _hide;
  final String _deviceId;
  final LinkedValues _values;

  /// Where it plays, and whether it can be reached.
  ValueListenable<LinkedDevice> get device => _values.device;

  /// Why something asked for was not done, in words for the viewer.
  Stream<String> get problems => _problems.stream;
  final _problems = StreamController<String>.broadcast();

  late final _latestSeek = _latest(SessionCommand.seek);
  late final _latestVolume = _latest(SessionCommand.volume);

  @override
  ValueListenable<PlayerSession?> get session => _values.session;
  @override
  ValueListenable<StreamStatus?> get status => _values.status;
  @override
  ValueListenable<bool> get playing => _values.playing;
  @override
  ValueListenable<bool> get running => _values.running;
  @override
  ValueListenable<bool> get buffering => _values.buffering;
  @override
  ValueListenable<bool> get completed => _values.completed;
  @override
  ValueListenable<Duration> get position => _values.position;
  @override
  ValueListenable<Duration> get duration => _values.duration;
  @override
  ValueListenable<List<TimelineSpan>> get buffered => _values.buffered;
  @override
  ValueListenable<double> get speed => _values.speed;
  @override
  ValueListenable<double> get volume => _values.volume;
  @override
  ValueListenable<PlaybackTracks> get tracks => _values.tracks;
  @override
  ValueListenable<PlaybackCaptions> get captions => _values.captions;
  @override
  ValueListenable<PlaybackDelays> get delays => _values.delays;

  /// The device said something new, or went out of reach.
  void update(LinkedPlayback playback) => _values.update(playback);

  LatestCommand _latest(String name) =>
      LatestCommand(_sender, _deviceId, name, expires: expires, waits: true);

  Map<String, dynamic> _meant(Map<String, dynamic> arguments) => {
    SessionCommand.session: _values.at.session.id,
    ...arguments,
  };

  Future<CommandResult> _ask(
    String name, [
    Map<String, dynamic> arguments = const {},
  ]) => _heard(
    _sender.send(
      _deviceId,
      name,
      arguments: _meant(arguments),
      epoch: _values.at.session.epoch,
      expires: expires,
      waits: true,
    ),
  );

  Future<CommandResult> _askLatest(
    LatestCommand command,
    Map<String, dynamic> arguments,
  ) => _heard(command.send(_meant(arguments), epoch: _values.at.session.epoch));

  Future<CommandResult> _heard(Future<CommandResult> result) {
    unawaited(
      result.then((r) {
        if (_values.isDisposed ||
            r.isDone ||
            r.status == CommandStatus.superseded) {
          return;
        }
        _problems.add(r.reason ?? '${_values.at.device.name} did not do that.');
      }),
    );
    return result;
  }

  /// Shows playback at [from] and on from there, until the device says where
  /// it is.
  void _moveFrom(
    Duration from,
    Future<CommandResult> command, {
    bool moving = false,
  }) => _values.askedAnchor.hold(
    PositionAnchor(
      position: from,
      rate: moving && _values.isOpen && !buffering.value ? speed.value : 0,
      at: _hub.now,
    ),
    command,
  );

  @override
  Future<void> play() => _run(true, SessionCommand.play);
  @override
  Future<void> pause() => _run(false, SessionCommand.pause);

  Future<void> _run(bool on, String name) async {
    final from = position.value, result = _ask(name);
    _values.askedPlaying.hold(on, result);
    _moveFrom(from, result, moving: on);
    _values.show();
    await result;
  }

  /// Waits at [position]: it plays on only once the stream there is ready.
  @override
  Future<void> seek(Duration position) async {
    final result = _askLatest(_latestSeek, {
      'positionMs': position.inMilliseconds,
    });
    _moveFrom(position, result);
    _values.show();
    await result;
  }

  @override
  Future<void> setSpeed(double speed) async {
    final from = position.value, moving = running.value && !buffering.value;
    final result = _ask(SessionCommand.speed, {'speed': speed});
    _values.askedSpeed.hold(speed, result);
    _values.speed.value = speed;
    if (moving) _moveFrom(from, result, moving: true);
    _values.show();
    await result;
  }

  @override
  Future<void> setVolume(double volume) async {
    final result = _askLatest(_latestVolume, {'volume': volume});
    _values.askedVolume.hold(volume, result);
    _values.show();
    await result;
  }

  @override
  Future<double> toggleMute() async {
    final muted = volume.value > 0;
    final result = _ask(SessionCommand.mute, {'muted': muted});
    _values.askedVolume.hold(muted ? 0 : _values.audible, result);
    _values.show();
    if ((await result).data['volume'] case final num level
        when level.isFinite && level >= 0) {
      _values.askedVolume.correct(level.toDouble(), result);
      _values.show();
    }
    return volume.value;
  }

  @override
  void chooseAudio(String id) {
    _values.askedAudio.hold(id, _ask(SessionCommand.audio, {'id': id}));
    _values.show();
  }

  @override
  void chooseCaptions(String id) {
    final result = _ask(SessionCommand.caption, {'id': id});
    _values.askedCaption.hold(id, result);
    _values.askedCaptionsOn.hold(true, result);
    _values.show();
  }

  @override
  void setCaptions(bool on) {
    _values.askedCaptionsOn.hold(on, _ask(SessionCommand.captions, {'on': on}));
    _values.show();
  }

  @override
  void setAudioDelay(Duration delay) {
    _values.askedAudioDelay.hold(
      delay,
      _ask(SessionCommand.audioDelay, {'ms': delay.inMilliseconds}),
    );
    _values.show();
  }

  @override
  void setCaptionDelay(Duration delay) {
    _values.askedCaptionDelay.hold(
      delay,
      _ask(SessionCommand.captionDelay, {'ms': delay.inMilliseconds}),
    );
    _values.show();
  }

  @override
  void next() {
    final to = session.value?.queue?.next;
    final result = _ask(SessionCommand.next, {'after': _values.shown.item.id});
    if (to == null) {
      _values.askedResolving.hold(true, result);
      _values.show();
    } else {
      _moveTo(to.id, result);
    }
  }

  @override
  void jump(int index) {
    final items = _values.shown.items;
    if (index < 0 || index >= items.length || index == _values.shown.index) {
      return;
    }
    final id = items[index].id;
    _moveTo(id, _ask(SessionCommand.jump, {'item': id}));
  }

  /// The viewer's own move to another item plays it, even from a pause.
  void _moveTo(String id, Future<CommandResult> result) {
    _values.askedItem.hold(id, result);
    _values.askedPlaying.hold(true, result);
    _values.show();
  }

  @override
  void retry() {
    _values.askedRetrying.hold(true, _ask(SessionCommand.retry));
    _values.show();
  }

  @override
  void retryNext() {
    _values.askedResolving.hold(true, _ask(SessionCommand.retryNext));
    _values.show();
  }

  @override
  void close() => _hide(_ask(SessionCommand.close));

  /// Puts it away here and leaves it playing there.
  void dismiss() => _hide();

  void dispose() {
    _values.dispose();
    unawaited(_problems.close());
  }
}
