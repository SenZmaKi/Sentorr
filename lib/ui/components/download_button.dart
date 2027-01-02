import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../player/models.dart';
import '../shared/theme/theme.dart';
import 'buttons.dart';
import 'download_control.dart';
import 'menu.dart';

/// Downloads [item] for offline viewing and shows how far along it is:
/// a ring fills as it downloads, then a check. Once started, pressing it
/// opens a menu to pause, cancel, play, show or delete. While it is not on
/// this device but is on a paired one, it says so ([DownloadControl]).
class DownloadButton extends ConsumerWidget {
  const DownloadButton({
    super.key,
    required this.item,
    this.labelled = false,
    this.playing = false,
    this.playingFrom,
  });

  final PlaybackItem item;

  /// [item] is open in the player, reading from [playingFrom]'s copy when
  /// set, otherwise from a torrent.
  final bool playing;
  final String? playingFrom;

  /// A secondary button with words, e.g. on the title page; otherwise an
  /// icon button for rows and cards.
  final bool labelled;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final control = DownloadControl.of(
      context,
      ref,
      item,
      playing: playing,
      playingFrom: playingFrom,
    );
    Widget trigger(VoidCallback? onTap) => DownloadFace(
      glyph: control.glyph,
      label: control.label,
      tooltip: control.tooltip,
      labelled: labelled,
      onTap: onTap,
    );
    if (control.actions.isEmpty) return trigger(control.start);
    return ActionMenu(
      actions: control.actions,
      builder: (context, menu) =>
          trigger(() => menu.isOpen ? menu.close() : menu.open()),
    );
  }
}

/// A download control's face: a secondary button with words where
/// [labelled], otherwise an icon button.
class DownloadFace extends StatelessWidget {
  const DownloadFace({
    super.key,
    required this.glyph,
    required this.label,
    required this.tooltip,
    required this.labelled,
    this.onTap,
  });

  final Widget glyph;
  final String label, tooltip;
  final bool labelled;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => labelled
      ? Tooltip(
          message: tooltip,
          child: SButton(label: label, leading: glyph, onPressed: onTap),
        )
      : SIconButton(
          icon: Icons.download_rounded,
          glyph: glyph,
          tooltip: tooltip,
          onPressed: onTap,
        );
}

/// A download's share as a ring on an inset track, around a small glyph
/// naming its state; spinning while the amount is unknown. [remote] rings
/// track another device's download, quieter than this one's.
class DownloadRing extends StatelessWidget {
  const DownloadRing({super.key, this.value, this.glyph, this.remote = false});

  /// 0–1; null while preparing.
  final double? value;
  final IconData? glyph;
  final bool remote;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return SizedBox.square(
      dimension: IconSizes.control,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned.fill(
            child: CircularProgressIndicator(
              value: value,
              strokeWidth: 2,
              color: remote ? c.foregroundSecondary : c.action,
              backgroundColor: c.surfaceInset,
              strokeCap: StrokeCap.round,
            ),
          ),
          if (glyph != null) Icon(glyph, size: 12, color: c.foreground),
        ],
      ),
    );
  }
}
