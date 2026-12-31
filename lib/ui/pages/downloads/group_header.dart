import 'package:flutter/material.dart';

import '../../../library/group_offline.dart';
import '../../components/buttons.dart';
import '../../components/cards/card_parts.dart';
import '../../components/progress_track.dart';
import '../../shared/theme/theme.dart';
import '../../shared/title_format.dart';
import 'row_frame.dart';
import 'transfer_stats.dart';

/// Heads downloads that belong together on the Downloads page: their
/// [title], how far they have come as one track, and pause, resume and
/// cancel for all of them as icon buttons, so the rows below keep the space.
class GroupHeader extends StatelessWidget {
  const GroupHeader({
    super.key,
    required this.title,
    required this.group,
    required this.noun,
    required this.item,
    required this.onPause,
    required this.onCancel,
  });

  final Widget title;
  final GroupOffline group;

  /// What the group and one of its items are called, e.g. `season` and
  /// `episode`.
  final String noun, item;
  final ValueChanged<bool> onPause;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final s = group;
    final moving = s.active || s.busy;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Space.s12,
        Space.s16,
        Space.s4,
        Space.s8,
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: Space.s2,
              children: [
                title,
                TransferStats(_facts(s)),
                if (moving) ...[
                  const SizedBox(height: Space.s4),
                  s.isEmpty
                      ? const _Indeterminate()
                      : ProgressTrack.value(s.progress),
                ],
              ],
            ),
          ),
          const SizedBox(width: Space.s8),
          ...keyedActions([
            if (s.active)
              s.allPaused
                  ? SIconButton(
                      key: const ValueKey('pause'),
                      icon: Icons.play_arrow_rounded,
                      tooltip: 'Resume $noun',
                      onPressed: () => onPause(false),
                    )
                  : SIconButton(
                      key: const ValueKey('pause'),
                      icon: Icons.pause_rounded,
                      tooltip: 'Pause $noun',
                      onPressed: () => onPause(true),
                    ),
            // Failed items go with it too, so the group can be cleared.
            if (moving || s.failed > 0)
              SIconButton(
                icon: Icons.close_rounded,
                tooltip: 'Cancel $noun',
                onPressed: onCancel,
              ),
          ]),
        ],
      ),
    );
  }

  List<MetaItem> _facts(GroupOffline s) => [
    if (s.finding)
      const MetaItem('Finding torrents', icon: Icons.manage_search_rounded)
    else if (s.queueing)
      MetaItem('Preparing ${item}s', icon: Icons.hourglass_empty_rounded),
    if (!s.isEmpty)
      MetaItem(
        s.downloaded == s.states.length
            ? '${s.downloaded} $item${s.downloaded == 1 ? '' : 's'}'
            : '${s.downloaded} of ${s.states.length} downloaded',
        technical: true,
      ),
    if (s.totalBytes > 0)
      MetaItem(
        s.active
            ? '${sizeLabel(s.downloadedBytes)} of ${sizeLabel(s.totalBytes)}'
            : sizeLabel(s.totalBytes),
        technical: true,
      ),
    if (s.active && !s.allPaused) ...[
      MetaItem(
        '${sizeLabel(s.bytesPerSecond.round())}/s',
        icon: Icons.arrow_downward_rounded,
        technical: true,
      ),
      MetaItem(
        '${sizeLabel(s.uploadBytesPerSecond.round())}/s',
        icon: Icons.arrow_upward_rounded,
        technical: true,
      ),
      MetaItem(
        '${s.seeds} seeds',
        icon: Icons.cloud_done_outlined,
        technical: true,
      ),
      MetaItem(
        '${s.peers} peers',
        icon: Icons.people_outline_rounded,
        technical: true,
      ),
      MetaItem(
        etaLabel(s.remainingBytes, s.bytesPerSecond) ?? 'Waiting for peers',
        icon: Icons.timer_outlined,
      ),
    ],
    if (s.active && s.allPaused)
      const MetaItem('Paused', icon: Icons.pause_rounded),
    if (s.failed > 0)
      MetaItem('${s.failed} failed', icon: Icons.error_outline_rounded),
  ];
}

/// A track with no amount yet, while a group's torrents are found.
class _Indeterminate extends StatelessWidget {
  const _Indeterminate();

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(Radii.full),
    child: LinearProgressIndicator(
      minHeight: 4,
      color: context.colors.action,
      backgroundColor: context.colors.surfaceInset,
    ),
  );
}
