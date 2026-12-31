import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:logging/logging.dart';

import '../../../player/session.dart';
import '../../../player/stream/subtitle_store.dart';
import '../../../player/stream/subtitles.dart';
import 'player_ui.dart';

final _log = Logger('sentorr.player.subtitles');

/// Asks for a subtitle file and shows it over the playing video, which plays
/// on behind the dialog.
class SubtitlePicker {
  SubtitlePicker(this.captions, this.session, this.ui);

  final PlaybackSubtitles captions;
  final PlayerSessionNotifier session;
  final PlayerUi ui;
  bool _open = false;

  static final _phone = Platform.isAndroid || Platform.isIOS;

  Future<void> choose(SubtitleStore store) async {
    if (_open) return;
    _open = true;
    final item = session.queue?.current.id;
    // The queue may move on, or the player close, behind the dialog.
    bool current() => item != null && session.queue?.current.id == item;
    try {
      final picked = await FilePicker.platform.pickFiles(
        dialogTitle: 'Load subtitle file',
        // Phones know few of these extensions, and would grey out the rest.
        type: _phone ? FileType.any : FileType.custom,
        allowedExtensions: _phone ? null : SubtitleStore.extensions,
      );
      final file = picked?.files.firstOrNull;
      if (file == null) return;
      final path = await store.keep(
        file.name,
        path: file.path,
        bytes: file.bytes,
      );
      if (current()) {
        captions.load(path);
      } else {
        _log.info('Subtitle file not loaded: its video is no longer playing');
      }
    } on SubtitleProblem catch (problem) {
      _log.info('Could not load a subtitle file: $problem');
      if (current()) _tell(problem.message);
    } on Object catch (error) {
      _log.info('Could not load a subtitle file: $error');
      if (current()) {
        _tell(
          error is PlatformException
              ? 'Couldn’t open a file picker'
              : 'Couldn’t load that file',
        );
      }
    } finally {
      _open = false;
      if (_phone) await _clearCopy();
    }
  }

  /// The picker's own copy, now that the store has one.
  Future<void> _clearCopy() async {
    try {
      await FilePicker.platform.clearTemporaryFiles();
    } on Object catch (error) {
      _log.info('Could not clear the picked file’s copy: $error');
    }
  }

  void _tell(String message) {
    ui.closePanel();
    ui.flash(PlayerFeedback(Icons.error_outline_rounded, label: message));
  }
}
