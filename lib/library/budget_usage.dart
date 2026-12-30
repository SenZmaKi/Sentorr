import 'dart:io';

import 'package:logging/logging.dart';

import '../downloads/models.dart';
import '../ui/shared/title_format.dart';
import 'models.dart';
import 'planner.dart';

final _log = Logger('sentorr.library.budget');

/// No room left in the download budget, and nothing could be deleted, or
/// the viewer kept the budget as it was.
class DownloadBudgetFull extends DownloadPlanException {
  const DownloadBudgetFull([
    super.message = 'Not enough room left in the space for downloads.',
  ]);
}

/// The drive itself has no room, whatever the budget allows.
class DownloadDiskFull extends DownloadBudgetFull {
  DownloadDiskFull({required int needs, required int left})
    : super(
        'It needs ${sizeLabel(needs)}, but the drive with your download '
        'folder has ${left <= 0 ? 'no room' : 'only ${sizeLabel(left)}'} left '
        'for it. Free up space or change the folder in settings.',
      );
}

/// Space downloads and copies take, by who asked for them.
class BudgetUsage {
  const BudgetUsage({
    required this.yours,
    required this.automatic,
    required this.budget,
  });

  /// What the viewer downloaded or copied, which only they delete.
  final int yours;

  /// Series and smart downloads, which make room by deleting watched ones.
  final int automatic;
  final int budget;

  int get used => yours + automatic;
  int get free => budget - used;
}

/// Whether [entry]'s finished file is gone from a Downloads folder that is
/// still there, so it takes no space. A folder that is gone too may be on a
/// drive that is unplugged, and keeps its place; so does anything on its way.
bool fileGone(LibraryEntry entry, DownloadItem? download) {
  if (download != null && !download.hasFinishedDownloading) return false;
  return !File(entry.path).existsSync() &&
      // The Downloads folder, above the title's.
      Directory(entry.saveDirectory).parent.existsSync();
}

/// The space [entry] takes: its known size, its download's, or its file's.
Future<int> entrySize(LibraryEntry entry, DownloadItem? download) async {
  if (entry.bytes case final bytes? when bytes > 0) return bytes;
  final file = download?.files
      .where((f) => f.index == entry.fileIndex)
      .firstOrNull;
  if (file != null && file.totalBytes > 0) return file.totalBytes;
  try {
    final saved = File(entry.path);
    if (await saved.exists()) return await saved.length();
  } on FileSystemException catch (error) {
    _log.info('Counting ${entry.item} as empty: ${error.message}');
  }
  return 0;
}
