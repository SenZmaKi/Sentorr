import 'package:flutter/material.dart';

import '../../../downloads/models.dart';
import '../../../library/models.dart';
import '../../components/cards/card_parts.dart';
import '../../shared/title_format.dart';
import 'row_frame.dart';
import '../../components/device_icon.dart';

/// Why a download waits, in the words of its row; null when [detail] is not
/// a reason to wait.
String? waitLabel(DownloadDetail? detail) => switch (detail) {
  DownloadDetail.waitsForPlayback => 'Waiting until playback stops',
  DownloadDetail.waitsForDownloads => 'Waiting for your own downloads',
  DownloadDetail.waitsForSlot => 'Queued behind other downloads',
  DownloadDetail.waitsForInternet => 'Waiting for the internet',
  DownloadDetail.waitsForWifi => 'Waiting for Wi-Fi',
  DownloadDetail.verifying || DownloadDetail.stalled || null => null,
};

/// Each state's icon, words and tone.
RowStatus rowStatus(OfflineState state, DownloadItem? d) => switch (state) {
  Downloading(
    :final status,
    :final progress,
    :final from,
    :final fromKind,
    :final detail,
  ) =>
    switch (status) {
      OfflineProgress.preparing => (
        Icons.hourglass_empty_rounded,
        'Preparing',
        RowTone.neutral,
      ),
      OfflineProgress.queued => (
        Icons.schedule_rounded,
        waitLabel(detail) ?? 'Queued',
        RowTone.neutral,
      ),
      OfflineProgress.paused => (
        Icons.pause_rounded,
        'Paused at ${(progress * 100).floor()}%',
        RowTone.neutral,
      ),
      OfflineProgress.downloading => switch (detail) {
        DownloadDetail.verifying => (
          Icons.fact_check_outlined,
          'Checking the finished file',
          RowTone.info,
        ),
        DownloadDetail.stalled => (
          Icons.hourglass_empty_rounded,
          'No one is sending it · still trying at '
              '${(progress * 100).floor()}%',
          RowTone.neutral,
        ),
        _ => (
          Icons.downloading_rounded,
          'Downloading ${(progress * 100).floor()}%',
          RowTone.info,
        ),
      },
      OfflineProgress.copying => switch (waitLabel(detail)) {
        final wait? => (Icons.schedule_rounded, wait, RowTone.neutral),
        null => (
          deviceIcon(fromKind),
          'Copying from $from ${(progress * 100).floor()}%',
          RowTone.info,
        ),
      },
    },
  Downloaded() => (
    Icons.download_done_rounded,
    d?.status == DownloadStatus.seeding
        ? 'Downloaded · sharing'
        : d != null && sharing(d)
        ? 'Downloaded · waiting to share'
        : 'Downloaded',
    RowTone.success,
  ),
  DownloadFailed() => (
    Icons.error_outline_rounded,
    'Download failed',
    RowTone.error,
  ),
  _ => (Icons.download_rounded, 'Not downloaded', RowTone.neutral),
};

/// Whether finished [d] shares its torrent, or waits its turn to.
bool sharing(DownloadItem d) =>
    d.hasFinishedDownloading && !d.status.isTerminal;

/// [entry]'s size on disk: what the queue knows, what was saved with it, or
/// its file. 0 when none say.
int sizeOf(LibraryEntry entry, DownloadItem? d, OfflineState state) {
  if (d != null && d.totalBytes > 0) return d.totalBytes;
  if (entry.bytes case final bytes?) return bytes;
  if (state is! Downloaded) return 0;
  final stat = entry.file.statSync();
  return stat.size < 0 ? 0 : stat.size;
}

/// Size, then while bytes move: down and up speed, seeds and peers, and
/// time left. Shown at fixed slots while downloading so the line does not
/// jump as speeds touch zero. With [shared], other downloads take from the
/// same torrent: its rates are theirs too, so they say nothing of when
/// this one is done.
List<MetaItem> transferFacts(
  LibraryEntry entry,
  OfflineState state,
  DownloadItem? d, {
  bool shared = false,
  DownloadSettings? settings,
}) {
  final size = sizeOf(entry, d, state);
  if (d == null) {
    return [
      if (size > 0)
        MetaItem(switch (state) {
          Downloading(:final progress) =>
            '${sizeLabel((size * progress).round())} of ${sizeLabel(size)}',
          _ => sizeLabel(size),
        }, technical: true),
    ];
  }
  final downloading = d.status == DownloadStatus.downloading;
  final live = downloading || d.status == DownloadStatus.seeding;
  final verifying = d.detail == DownloadDetail.verifying;
  final from = shared ? ' for the torrent' : '';
  String speed(double v) => '${sizeLabel(v.round())}/s$from';
  return [
    if (size > 0)
      MetaItem(
        state is Downloaded
            ? sizeLabel(size)
            : '${sizeLabel(d.downloadedBytes)} of ${sizeLabel(size)}',
        technical: true,
      ),
    if (entry.release.resolution case final resolution?)
      MetaItem('${resolution}p', technical: true),
    if (downloading && !verifying)
      MetaItem(
        speed(d.downloadBytesPerSecond),
        icon: Icons.arrow_downward_rounded,
        technical: true,
      ),
    if (live)
      MetaItem(
        speed(d.uploadBytesPerSecond),
        icon: Icons.arrow_upward_rounded,
        technical: true,
      ),
    if (live) ...[
      MetaItem(
        '${d.seeds} seeds',
        icon: Icons.cloud_done_outlined,
        technical: true,
      ),
      MetaItem(
        '${d.peers} peers',
        icon: Icons.people_outline_rounded,
        technical: true,
      ),
    ],
    if (downloading &&
        !verifying &&
        d.detail != DownloadDetail.stalled &&
        (!shared || d.downloadBytesPerSecond <= 0))
      MetaItem(
        etaLabel(d.totalBytes - d.downloadedBytes, d.downloadBytesPerSecond) ??
            'Waiting for peers',
        icon: Icons.timer_outlined,
      ),
    if (state is Downloaded && sharing(d)) _shared(d, settings),
  ];
}

/// How much [d] has shared, and how much it is asked to.
MetaItem _shared(DownloadItem d, DownloadSettings? settings) {
  final sent = sizeLabel(d.uploadedBytes);
  if (settings == null || settings.seedingMode != SeedingMode.limited) {
    return MetaItem('$sent shared', icon: Icons.balance_rounded);
  }
  final target = sizeLabel((d.totalBytes * settings.seedRatio).round());
  final started = d.seedingStartedAt;
  final left = started == null
      ? Duration.zero
      : settings.seedTime - DateTime.now().difference(started);
  return MetaItem(
    '$sent of $target shared'
    '${left.inMinutes > 0 ? ', for ${durationLabel(left)} more' : ''}',
    icon: Icons.balance_rounded,
  );
}
