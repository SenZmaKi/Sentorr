import 'dart:async';

import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';

/// Resolve both native selections while the menu is open. MediaKit's track
/// stream describes requests, which need not match the native selection.
class PlayerTrackSelection extends StatefulWidget {
  const PlayerTrackSelection({
    super.key,
    required this.player,
    required this.tracks,
    required this.track,
    required this.builder,
    this.readAudioId,
    this.readSubtitleId,
  });

  final Player player;
  final Tracks tracks;
  final Track track;
  final Widget Function(Track) builder;
  final Future<String?> Function()? readAudioId, readSubtitleId;

  @override
  State<PlayerTrackSelection> createState() => _PlayerTrackSelectionState();
}

class _PlayerTrackSelectionState extends State<PlayerTrackSelection> {
  Track _selection = const Track();
  int _revision = 0;
  Timer? _timer;
  bool _reading = false;

  @override
  void initState() {
    super.initState();
    _resolve();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!_reading) _resolve();
    });
  }

  @override
  void didUpdateWidget(PlayerTrackSelection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.player != widget.player ||
        oldWidget.tracks != widget.tracks ||
        oldWidget.track != widget.track) {
      _selection = const Track();
      _resolve();
    }
  }

  Future<String?> _read(
    String property,
    String fallback,
    Future<String?> Function()? override,
  ) async {
    try {
      final native = widget.player.platform;
      if (override != null) {
        return await override().timeout(const Duration(milliseconds: 500));
      }
      if (native is NativePlayer) {
        return await native
            .getProperty(property)
            .timeout(const Duration(milliseconds: 500));
      }
      return fallback;
    } on Object {
      return null;
    }
  }

  Future<void> _resolve() async {
    final revision = ++_revision;
    _reading = true;
    final ids = await Future.wait([
      _read('aid', widget.track.audio.id, widget.readAudioId),
      _read('sid', widget.track.subtitle.id, widget.readSubtitleId),
    ]);
    if (!mounted || revision != _revision) return;
    _reading = false;
    final audio = widget.tracks.audio
        .where((t) => t.id == ids[0] && t.id != 'auto')
        .firstOrNull;
    final subtitle = widget.tracks.subtitle
        .where((t) => t.id == ids[1] && t.id != 'auto')
        .firstOrNull;
    final next = widget.track.copyWith(
      audio: audio ?? AudioTrack.auto(),
      subtitle: subtitle ?? SubtitleTrack.auto(),
    );
    if (_selection != next) setState(() => _selection = next);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(_selection);
}
