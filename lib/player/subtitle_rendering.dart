import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:logging/logging.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path/path.dart' as p;

import '../settings/subtitle_style.dart';
import 'stream/subtitles.dart';

final _log = Logger('sentorr.player.subtitles');

/// What a subtitle track is made of, which decides who can draw it.
enum SubtitleFormat {
  /// SRT and the like: words, and nothing about how they look.
  text,

  /// ASS and SSA, with their own fonts, colours and places.
  styled,

  /// PGS and VobSub: pictures, with no text in them.
  image;

  static SubtitleFormat of(SubtitleTrack track) {
    if (track.uri) {
      return switch (p.extension(track.id).toLowerCase()) {
        '.ass' || '.ssa' => styled,
        '.sup' || '.idx' => image,
        _ => text,
      };
    }
    if (track.data) {
      return track.id.trimLeft().startsWith('[Script Info]') ? styled : text;
    }
    return switch (track.codec) {
      'ass' || 'ssa' => styled,
      'hdmv_pgs_subtitle' ||
      'dvd_subtitle' ||
      'dvb_subtitle' ||
      'xsub' => image,
      _ => text,
    };
  }
}

/// Who draws the chosen subtitles.
enum SubtitleOutput {
  app('App'),
  native('Native'),

  /// Pictures on Direct surface, which mpv cannot draw on.
  unavailable('Unavailable');

  const SubtitleOutput(this.label);
  final String label;
}

/// Decides whether the app or mpv draws the chosen subtitles, so that only one
/// ever does, and gives mpv the viewer's look for those it draws.
class SubtitleRendering extends ChangeNotifier {
  SubtitleRendering(
    this._player,
    this._captions, {
    required this.direct,
    this.renderer = _auto,
    this.style = _usual,
    @visibleForTesting this.write,
  }) {
    _captions.drawable = (track) =>
        !direct() || SubtitleFormat.of(track) != SubtitleFormat.image;
    _captions.addListener(update);
    update();
  }

  static SubtitleRenderer _auto() => SubtitleRenderer.auto;
  static SubtitleStyle _usual() => const SubtitleStyle();

  final Player _player;
  final PlaybackSubtitles _captions;

  /// Whether the video in use goes straight to a surface mpv cannot draw on,
  /// whatever the settings say.
  final bool Function() direct;
  final SubtitleRenderer Function() renderer;
  final SubtitleStyle Function() style;

  /// Stands in for libmpv.
  final Future<void> Function(String name, String value)? write;

  SubtitleFormat _format = SubtitleFormat.text;
  SubtitleOutput _output = SubtitleOutput.app;
  final _written = <String, String>{};
  Future<void> _commands = Future.value();
  bool _disposed = false;

  /// Of the chosen track, or plain text without one.
  SubtitleFormat get format => _format;
  SubtitleOutput get output => _output;

  /// Direct surface overrides the viewer's choice of renderer.
  bool get forcedToApp => direct() && _output == SubtitleOutput.app;

  /// Whether [SubtitleStyle.background] shows: only plain text has none of
  /// its own. Size and position reach every format.
  bool get hasBackground => _format == SubtitleFormat.text;

  /// Takes up a changed track, video output or setting.
  void update() {
    if (_disposed) return;
    final track = _captions.track;
    final format = track == null
        ? SubtitleFormat.text
        : SubtitleFormat.of(track);
    final output = _choose(format);
    final changed = format != _format || output != _output;
    _format = format;
    _output = output;
    _commands = _commands.then((_) => _apply());
    if (!changed) return;
    _log.info(
      output == SubtitleOutput.unavailable
          ? 'Picture subtitles cannot be shown on Direct surface'
          : 'Subtitles (${format.name}) drawn by ${output.name}',
    );
    notifyListeners();
  }

  SubtitleOutput _choose(SubtitleFormat format) {
    if (format == SubtitleFormat.image) {
      return direct() ? SubtitleOutput.unavailable : SubtitleOutput.native;
    }
    if (direct()) return SubtitleOutput.app;
    return switch (renderer()) {
      SubtitleRenderer.app => SubtitleOutput.app,
      SubtitleRenderer.native => SubtitleOutput.native,
      SubtitleRenderer.auto =>
        format == SubtitleFormat.styled
            ? SubtitleOutput.native
            : SubtitleOutput.app,
    };
  }

  Map<String, String> get _options {
    final look = style();
    return {
      // MediaKit turns this off, which strips every style.
      'sub-ass': 'yes',
      'sub-scale': (look.scale / 100).toStringAsFixed(2),
      'sub-pos': '${look.position}',
      // About the size of the app's own text. These reach plain text only.
      'sub-font-size': '36',
      ...switch (look.background) {
        SubtitleBackground.box => const {
          'sub-border-style': 'background-box',
          'sub-back-color': '#99000000',
          'sub-outline-size': '0',
          'sub-shadow-offset': '4',
        },
        SubtitleBackground.outline => const {
          'sub-border-style': 'outline-and-shadow',
          'sub-back-color': '#00000000',
          'sub-outline-size': '2',
          'sub-shadow-offset': '0',
        },
        SubtitleBackground.none => const {
          'sub-border-style': 'outline-and-shadow',
          'sub-back-color': '#99000000',
          'sub-outline-size': '0',
          'sub-shadow-offset': '1',
        },
      },
      // Last, so the first line is drawn as it should look.
      'sub-visibility': _captions.visible && _output == SubtitleOutput.native
          ? 'yes'
          : 'no',
    };
  }

  Future<void> _apply() async {
    final native = _player.platform;
    final write =
        this.write ?? (native is NativePlayer ? native.setProperty : null);
    if (write == null) return;
    for (final MapEntry(key: name, :value) in _options.entries) {
      if (_disposed) return;
      if (_written[name] == value) continue;
      try {
        await write(name, value);
        _written[name] = value;
      } on Object catch (error) {
        _log.info('Could not set $name for subtitles: $error');
      }
    }
  }

  @override
  Future<void> dispose() async {
    _disposed = true;
    _captions.removeListener(update);
    _captions.drawable = null;
    super.dispose();
    await _commands;
  }
}
