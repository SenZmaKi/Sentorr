import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../library/models.dart';
import '../../library/notifier.dart';
import '../../library/pending_downloads.dart';
import '../../library/torrent_changes.dart';
import '../../player/models.dart';
import '../../sync/elsewhere.dart';
import '../shared/download_actions.dart';
import '../shared/theme/theme.dart';
import 'device_icon.dart';
import 'download_button.dart';
import 'download_menu.dart';
import 'elsewhere_control.dart';
import 'menu.dart';

/// An item's download as a control: how it stands and what pressing it does,
/// whether that is a button of its own or a row in a menu.
class DownloadControl {
  const DownloadControl({
    required this.glyph,
    required this.icon,
    required this.label,
    required this.tooltip,
    this.start,
    this.actions = const [],
  });

  /// Watches the state of [item], which is open in the player with
  /// [playing], reading from [playingFrom]'s copy when set.
  factory DownloadControl.of(
    BuildContext context,
    WidgetRef ref,
    PlaybackItem item, {
    bool playing = false,
    String? playingFrom,
  }) {
    final state = ref.watch(offlineStateProvider(item.id));
    if (state is NotDownloaded) {
      if (ref.watch(elsewhereOfProvider(item.id)) case final elsewhere?) {
        return elsewhereControl(
          context,
          ref,
          elsewhere,
          playing: playing,
          playingFrom: playingFrom,
        );
      }
    }
    final look = _Look.of(context, state);
    final removal = ref.watch(
      pendingRemovalsProvider.select((all) => all[item.id]),
    );
    final asked = state is Planning
        ? ref.watch(pendingDownloadsProvider.select((all) => all[item.id]))
        : null;
    return DownloadControl(
      glyph: look.glyph,
      icon: switch (state) {
        NotDownloaded() => Icons.download_rounded,
        Planning() || Downloading() => Icons.downloading_rounded,
        Downloaded() => Icons.download_done_rounded,
        DownloadFailed() => Icons.error_outline_rounded,
      },
      label: look.label,
      tooltip: look.tooltip,
      start: state is NotDownloaded ? () => ref.download(context, item) : null,
      actions: downloadMenu(
        context,
        ref,
        state,
        removal: removal,
        pending: asked,
        change: ref.watch(torrentChangesProvider.select((all) => all[item.id])),
      ),
    );
  }

  final Widget glyph;

  /// The state at a glance where [glyph] cannot go.
  final IconData icon;
  final String label, tooltip;

  /// Starts the download, when there is none yet.
  final VoidCallback? start;

  /// What a download already under way, or held elsewhere, offers.
  final List<MenuAction> actions;
}

/// The glyph, words and tooltip for a download's state.
class _Look {
  const _Look(this.glyph, this.label, this.tooltip);
  final Widget glyph;
  final String label, tooltip;

  static _Look of(BuildContext context, OfflineState state) {
    final c = context.colors;
    String percent(double p) => '${(p * 100).floor()}%';
    return switch (state) {
      NotDownloaded() => _Look(
        Icon(
          Icons.download_rounded,
          size: IconSizes.control,
          color: c.foreground,
        ),
        'Download',
        'Download',
      ),
      Planning() => const _Look(
        DownloadRing(),
        'Preparing',
        'Finding a torrent to download',
      ),
      Downloading(
        :final progress,
        :final status,
        :final from,
        :final fromKind,
      ) =>
        switch (status) {
          OfflineProgress.preparing => const _Look(
            DownloadRing(),
            'Preparing',
            'Getting the torrent ready',
          ),
          OfflineProgress.queued => _Look(
            DownloadRing(value: progress, glyph: Icons.more_horiz_rounded),
            'Queued',
            'Waiting to download · ${percent(progress)}',
          ),
          OfflineProgress.downloading => _Look(
            DownloadRing(value: progress, glyph: Icons.arrow_downward_rounded),
            'Downloading ${percent(progress)}',
            'Downloading · ${percent(progress)}',
          ),
          OfflineProgress.paused => _Look(
            DownloadRing(value: progress, glyph: Icons.pause_rounded),
            'Paused ${percent(progress)}',
            'Paused · ${percent(progress)}',
          ),
          OfflineProgress.copying => _Look(
            DownloadRing(value: progress, glyph: deviceIcon(fromKind)),
            'Copying ${percent(progress)}',
            'Copying from $from · ${percent(progress)}',
          ),
        },
      Downloaded() => _Look(
        Icon(
          Icons.download_done_rounded,
          size: IconSizes.control,
          color: c.success,
        ),
        'Downloaded',
        'Downloaded · watch offline',
      ),
      DownloadFailed(:final error) => _Look(
        Icon(
          Icons.error_outline_rounded,
          size: IconSizes.control,
          color: c.error,
        ),
        'Download failed',
        error == null ? 'Download failed' : 'Download failed · $error',
      ),
    };
  }
}
