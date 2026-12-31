import 'dart:io';

import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;

final _log = Logger('sentorr.files');

/// Whether Sentorr can save in [path], found by saving there: a folder with
/// a file in it, as a torrent does, both removed again. A picker can hand
/// over a folder the system won't let the app write to, e.g. an SD card's.
Future<bool> canSaveIn(String path) async {
  Directory? folder;
  try {
    await Directory(path).create(recursive: true);
    folder = await Directory(path).createTemp('sentorr-check-');
    // Not a video: Android lets apps save media where it refuses the rest.
    await File(p.join(folder.path, 'check.part')).writeAsString('x');
    return true;
  } on FileSystemException catch (error) {
    _log.warning('Cannot save in $path: $error');
    return false;
  } finally {
    try {
      await folder?.delete(recursive: true);
    } on FileSystemException catch (error) {
      _log.warning('Could not remove ${folder?.path}: $error');
    }
  }
}
