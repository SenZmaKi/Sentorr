import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:logging/logging.dart';

import '../../../shared/errors/error_reports.dart';
import '../../../shared/folder_check.dart';

final _log = Logger('sentorr.settings.folders');

/// Asks for a folder, [title] saying what for; null when none was chosen,
/// also as nothing here can choose one, e.g. on a TV without a file manager,
/// which the viewer is told.
Future<String?> chooseFolder(String title) async {
  try {
    return await FilePicker.platform.getDirectoryPath(dialogTitle: title);
  } on PlatformException catch (error) {
    _log.info('Could not open a folder picker: $error');
    ErrorReports.report(
      'Can\'t choose a folder here',
      'This device has no app to choose folders with, so the folder stays as '
          'it is. Installing a file manager may add one.',
    );
    return null;
  }
}

/// Whether a folder just chosen can be saved in, telling the viewer when it
/// can't, so the setting stays as it was.
Future<bool> folderAccepted(String path) async {
  if (await canSaveIn(path)) return true;
  ErrorReports.report(
    'Can\'t use that folder',
    'Sentorr isn\'t allowed to save files in $path. Choose another one.',
  );
  return false;
}
