import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../backup/notifier.dart';
import '../following/auto_downloads.dart';
import '../following/release_alerts.dart';
import '../library/integrity_audit.dart';
import '../library/offline_warmup.dart';
import '../library/subtitles.dart';
import '../shared/cleanup.dart';
import '../smart_downloads/controller.dart';

/// Stops what starts work on its own, so nothing begins a download, search
/// or backup while shutdown closes the download queue, torrent engine and
/// network under it. Each stops even when another fails.
Future<void> stopBackgroundServices(ProviderContainer container) => cleanupAll([
  () => container.read(smartDownloadsProvider).dispose(),
  () => container.read(autoDownloadsProvider).dispose(),
  () => container.read(releaseAlertsProvider).dispose(),
  () => container.read(backupProvider.notifier).stop(),
  // It has no handle of its own; disposing it ends its warm-up loop.
  () => container.invalidate(offlineWarmupProvider),
  () => container.read(integrityAuditProvider).dispose(),
  () => container.read(librarySubtitlesProvider).dispose(),
]);
