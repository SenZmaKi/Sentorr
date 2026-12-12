import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../downloads/manager.dart';
import '../library/budget.dart';
import '../library/models.dart';
import '../library/notifier.dart';
import '../settings/notifier.dart';
import '../smart_downloads/controller.dart';

final _log = Logger('sentorr.settings');

final settingsResetProvider = Provider<SettingsReset>(SettingsReset.new);

/// What resetting settings would do to downloads, for its confirmation.
class ResetImpact {
  const ResetImpact({
    required this.smartOn,
    required this.handed,
    required this.unfinished,
    required this.handedBytes,
    required this.usage,
  });

  /// Whether smart downloads are on, to turn off.
  final bool smartOn;

  /// Smart downloads that become the viewer's, and those still unfinished.
  final int handed, unfinished;
  final int handedBytes;
  final BudgetUsage usage;

  /// What the viewer's own downloads take once smart ones are theirs.
  int get yours => usage.yours + handedBytes;

  /// Whether their own downloads then take more than the budget, which
  /// stays as it is.
  bool get overBudget => yours > usage.budget;

  /// The budget left for series to download new episodes into.
  int get room => usage.budget - yours;
}

/// Restores default settings without deleting any download: smart
/// downloads turn off, and the ones they made become the viewer's.
class SettingsReset {
  SettingsReset(this._ref);
  final Ref _ref;

  Future<ResetImpact> impact() async {
    final downloads = {
      for (final d in _ref.read(downloadsProvider).value ?? const []) d.id: d,
    };
    var handed = 0, unfinished = 0, bytes = 0;
    for (final entry in _smart()) {
      final download = downloads[entry.downloadId];
      handed++;
      if (offlineStateOf(entry, download) is! Downloaded) unfinished++;
      bytes += await entrySize(entry, download);
    }
    return ResetImpact(
      smartOn: _ref.read(settingsProvider).smart.enabled,
      handed: handed,
      unfinished: unfinished,
      handedBytes: bytes,
      usage: await _ref.read(downloadBudgetProvider).usage(),
    );
  }

  /// Says how many smart downloads became the viewer's.
  Future<int> reset() {
    final smart = _ref.read(smartDownloadsProvider);
    return smart.paused(() async {
      final ids = [for (final e in _smart()) e.id];
      for (final id in ids) {
        await smart.keep(id);
      }
      await _ref.read(settingsProvider.notifier).reset();
      _log.info(
        'Reset settings'
        '${ids.isEmpty ? '' : '; ${ids.length} smart downloads are now the viewer\'s'}',
      );
      return ids.length;
    });
  }

  Iterable<LibraryEntry> _smart() =>
      _ref.read(libraryProvider).where((e) => e.origin == LibraryOrigin.smart);
}
