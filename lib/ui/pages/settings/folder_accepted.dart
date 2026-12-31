import '../../../shared/errors/error_reports.dart';
import '../../../shared/folder_check.dart';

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
