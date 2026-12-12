import 'dart:io';

import 'package:logging/logging.dart';

import '../downloads/models.dart';
import 'models.dart';
import 'planner.dart';

final _log = Logger('sentorr.library.budget');

/// No room left in the download budget, and nothing could be deleted, or
/// the viewer kept the budget as it was.
class DownloadBudgetFull extends DownloadPlanException {
  const DownloadBudgetFull()
    : super('Not enough room left in the space for downloads.');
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
