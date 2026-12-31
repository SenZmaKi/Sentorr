import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart';

import 'listenable_views.dart';
import 'playback_tracks.dart';
import 'stream/subtitles.dart';
import 'track_labels.dart';

/// The open file's tracks. MediaKit reports requested ones, which need not
/// match the native selection, so that is read every second while a menu
/// shows it.
class LocalTracks extends WhileListened
    implements ValueListenable<PlaybackTracks> {
  LocalTracks(
    this._player, {
    required this.failed,
    @visibleForTesting this.readAudioId,
    @visibleForTesting this.readSubtitleId,
  });

  final Player _player;
  final ValueListenable<String?> failed;

  /// Stand in for libmpv.
  final Future<String?> Function()? readAudioId, readSubtitleId;

  static const _unknown = (audio: null, subtitle: null);
  ({AudioTrack? audio, SubtitleTrack? subtitle}) _selected = _unknown;
  var _subscriptions = <StreamSubscription<Object?>>[];
  Timer? _timer;
  bool _reading = false;
  int _revision = 0;

  @override
  PlaybackTracks get value {
    final audio = _selected.audio, subtitle = _selected.subtitle;
    return PlaybackTracks(
      audio: [
        for (final t in _player.state.tracks.audio)
          if (_isReal(t.id)) MediaTrack(t.id, audioLabel(t)),
      ],
      playing: audio == null ? null : MediaTrack(audio.id, audioLabel(audio)),
      failed: failed.value,
      captions: subtitle == null
          ? null
          : MediaTrack(captionTrackId(subtitle), subtitleLabel(subtitle)),
    );
  }

  @override
  void started() {
    _subscriptions = [
      _player.stream.tracks.listen((_) => _changed()),
      _player.stream.track.listen((_) => _changed()),
    ];
    failed.addListener(notifyListeners);
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!_reading) unawaited(_resolve());
    });
    unawaited(_resolve());
  }

  @override
  void stopped() {
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    failed.removeListener(notifyListeners);
    _timer?.cancel();
    _revision++;
    _selected = _unknown;
  }

  void _changed() {
    _selected = _unknown;
    unawaited(_resolve());
    notifyListeners();
  }

  Future<void> _resolve() async {
    final revision = ++_revision;
    _reading = true;
    final requested = _player.state.track;
    final ids = await Future.wait([
      _read('aid', requested.audio.id, readAudioId),
      _read('sid', requested.subtitle.id, readSubtitleId),
    ]);
    if (revision != _revision) return;
    _reading = false;
    final tracks = _player.state.tracks;
    final next = (
      audio: tracks.audio
          .where((t) => t.id == ids[0] && _isReal(t.id))
          .firstOrNull,
      subtitle: tracks.subtitle
          .where((t) => t.id == ids[1] && _isReal(t.id))
          .firstOrNull,
    );
    if (next == _selected) return;
    _selected = next;
    notifyListeners();
  }

  Future<String?> _read(
    String property,
    String requested,
    Future<String?> Function()? override,
  ) async {
    final native = _player.platform;
    final read =
        override ??
        (native is NativePlayer ? () => native.getProperty(property) : null);
    try {
      return read == null
          ? requested
          : await read().timeout(const Duration(milliseconds: 500));
    } on Object {
      return null;
    }
  }
}

bool _isReal(String id) => id != 'auto' && id != 'no';

String captionTrackId(SubtitleTrack track) => 'track ${track.id}';
String captionFileId(SubtitleDownload download) =>
    'file ${download.file.index}';

/// [captions] as the player's controls see them.
PlaybackCaptions localCaptions(PlaybackSubtitles captions) => PlaybackCaptions(
  enabled: captions.enabled,
  tracks: [
    for (final t in captions.embedded)
      CaptionTrack(captionTrackId(t), subtitleLabel(t)),
    for (final f in captions.files)
      CaptionTrack(
        captionFileId(f),
        f.label,
        file: true,
        progress: f.ready ? null : f.progress,
        failed: f.failed,
      ),
  ],
  fileId: switch (captions.selected) {
    final file? => captionFileId(file),
    null => null,
  },
);
