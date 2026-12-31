import 'package:flutter/foundation.dart';
import 'package:logging/logging.dart';
import 'package:media_kit/media_kit.dart';

import '../settings/file_delays.dart';
import 'stream/stream_status.dart';

final _log = Logger('sentorr.player.tracks');

/// Shifts a file's audio or subtitles against its picture, for releases that
/// are out of sync. Belongs to the open file: it comes back with that file,
/// and another starts with its own or none.
///
/// One subtitle delay serves all of a file's subtitle tracks. The same track
/// has different names as a stream's sidecar, beside a download and from a
/// paired device, so a delay kept per track would go missing between them.
class TrackDelay extends ChangeNotifier {
  TrackDelay(
    this._player,
    this._status, {
    this.saved,
    this.remember,
    @visibleForTesting this.setProperty,
  }) {
    _status.addListener(_statusChanged);
    _statusChanged();
  }

  static const step = Duration(milliseconds: 100);
  static const limit = FileDelays.limit;

  final Player _player;
  final ValueListenable<StreamStatus?> _status;

  /// What was remembered for a file, by [StreamStatus.fileKey].
  final FileDelays? Function(String file)? saved;
  final void Function(String file, FileDelays delays)? remember;

  /// Stands in for libmpv.
  final Future<void> Function(String property, String value)? setProperty;

  FileDelays _delays = const FileDelays();
  String? _file;
  StreamStage? _stage;
  Future<void> _commands = Future.value();
  bool _disposed = false;

  FileDelays get current => _delays;

  /// Positive plays later.
  Duration get audio => _delays.audio;
  Duration get subtitles => _delays.subtitles;

  /// Whether a change comes back the next time this file plays.
  bool get remembers => _file != null && remember != null;

  Future<void> setAudio(Duration value) =>
      _choose(FileDelays(audio: _bounded(value), subtitles: subtitles));

  Future<void> setSubtitles(Duration value) =>
      _choose(FileDelays(audio: audio, subtitles: _bounded(value)));

  Future<void> _choose(FileDelays value) {
    if (_file case final file?) remember?.call(file, value);
    return _set(value);
  }

  Duration _bounded(Duration value) => value > limit
      ? limit
      : value < -limit
      ? -limit
      : value;

  Future<void> _set(FileDelays value) {
    final before = _delays;
    _delays = value;
    notifyListeners();
    return Future.wait([
      if (value.audio != before.audio) _apply('audio-delay', () => audio),
      if (value.subtitles != before.subtitles)
        _apply('sub-delay', () => subtitles),
    ]);
  }

  /// Writes go one at a time, each with the [value] of its moment, so a slow
  /// one for an earlier file cannot land on the file opened since.
  Future<void> _apply(String property, Duration Function() value) =>
      _commands = _commands.then((_) async {
        final native = _player.platform;
        final write =
            setProperty ?? (native is NativePlayer ? native.setProperty : null);
        if (_disposed || write == null) return;
        final delay = value();
        try {
          await write(property, '${delay.inMilliseconds / 1000}');
        } on Object catch (error) {
          _log.info('Could not set $property to $delay: $error');
        }
      });

  void _statusChanged() {
    final status = _status.value, before = _stage;
    final stage = _stage = status?.stage;
    // A reconnect keeps the same file.
    if (stage == StreamStage.reconnecting) return;
    if (status?.fileKey case final file?) {
      if (file != _file) _opened(file);
      return;
    }
    switch (stage) {
      case null:
        _file = null;
      case StreamStage.finding || StreamStage.connecting:
        _opened(null);
      // A copy that cannot be named; a torrent names its file soon after.
      case StreamStage.preparing when before != stage:
        final reconnected = before == StreamStage.reconnecting && _file == null;
        if (!reconnected) _opened(null);
      default:
    }
  }

  void _opened(String? file) {
    final delays =
        (file == null ? null : saved?.call(file)) ?? const FileDelays();
    if (file == _file && delays == _delays) return;
    _file = file;
    if (!delays.isZero) {
      _log.info(
        'Restored delays: audio ${delays.audio}, '
        'subtitles ${delays.subtitles}',
      );
    }
    _set(delays).ignore();
  }

  @override
  void dispose() {
    _disposed = true;
    _status.removeListener(_statusChanged);
    super.dispose();
  }
}
