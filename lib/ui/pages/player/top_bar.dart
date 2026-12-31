import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../sync/continuity/host.dart';

import '../../../player/models.dart';
import '../../../imdb/models.dart';
import '../../../player/stream/torrent_playback.dart';
import '../../components/artwork_frame.dart';
import '../../components/download_button.dart';
import '../../components/player_control.dart';
import '../../components/title_link.dart';
import '../../shared/layout/adaptive.dart';
import '../../shared/theme/theme.dart';
import '../../shared/title_format.dart';
import 'player_layout.dart';
import 'player_ui.dart';
import 'torrent_stats.dart';

/// Back, then what is playing: the series over the episode, or the movie.
/// The live torrent behind it trails, beside close.
class TopBar extends StatelessWidget {
  const TopBar({
    super.key,
    required this.item,
    required this.fallbackTitle,
    required this.stream,
    required this.onBack,
    required this.onClose,
    this.devicePicker,
  });

  final PlaybackItem? item;
  final ValueListenable<StreamStatus?> stream;

  /// Shown while the first item is still being resolved.
  final String fallbackTitle;

  /// Docks the player (leaving full screen if needed); [onClose] stops
  /// it. Full screen itself belongs only to the bar's trailing control.
  final VoidCallback onBack;

  /// Null for playback elsewhere, which its own button ends and whose
  /// torrent is not known.
  final VoidCallback? onClose;

  /// Where to choose the device it plays on, before what trails.
  final Widget? devicePicker;

  @override
  Widget build(BuildContext context) {
    final ui = PlayerUiScope.of(context);
    final item = this.item;
    final eyebrow = item == null
        ? null
        : item.isEpisode
        ? item.series!.title
        : [kindLabel(item.title), ?yearLabel(item.title)].join(' · ');
    final heading = item?.name ?? fallbackTitle;
    return MouseRegion(
      onEnter: (_) => ui.hovering = true,
      onExit: (_) => ui.hovering = false,
      child: Padding(
        // A floating bar already insets its content.
        padding: context.player.floatingBars
            ? const EdgeInsets.all(Space.s8)
            : context.clearOfEdges(Space.s16),
        // While docking, the player is briefly too narrow for any of it.
        child: LayoutBuilder(
          builder: (context, box) => box.maxWidth < _narrowest
              ? const SizedBox.shrink()
              : _row(context, context.playerLayout, eyebrow, heading),
        ),
      ),
    );
  }

  static const _narrowest = 240.0;

  Widget _row(
    BuildContext context,
    PlayerLayout layout,
    String? eyebrow,
    String heading,
  ) {
    final item = this.item;
    final ui = PlayerUiScope.of(context);
    final panelOpen = ui.fullscreen && ui.panel != PlayerPanel.none;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // A remote has a Back button of its own for this.
        if (!layout.remote) ...[
          _BarButton(
            icon: Icons.keyboard_arrow_down_rounded,
            tooltip: onClose == null
                ? 'Back to browsing (i)'
                : 'Keep watching while browsing (i)',
            onPressed: panelOpen ? null : onBack,
          ),
          const SizedBox(width: Space.s16),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              // A short window keeps its height for the picture.
              if (eyebrow != null && !layout.short)
                if (item?.series case final series?)
                  TitleLink(
                    title: series,
                    season: item?.season,
                    beforeOpen: onBack,
                    preview: false,
                    child: Text(
                      eyebrow,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.type.label.copyWith(
                        color: context.player.foregroundSecondary,
                      ),
                    ),
                  )
                else
                  Text(
                    eyebrow,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.type.label.copyWith(
                      color: context.player.foregroundSecondary,
                    ),
                  ),
              if (item == null)
                Text(
                  heading,
                  style: context.type.subtitle.copyWith(
                    color: context.player.foreground,
                  ),
                )
              else
                TitleLink(
                  title: item.series ?? item.title,
                  episode: item.isEpisode
                      ? ImdbEpisode(
                          title: item.title,
                          seasonNumber: item.season,
                          episodeNumber: item.episode,
                        )
                      : null,
                  season: item.season,
                  beforeOpen: onBack,
                  preview: false,
                  child: Text.rich(
                    TextSpan(
                      children: [
                        if (item.isEpisode)
                          TextSpan(
                            text: '${episodeCode(item.season, item.episode)}  ',
                            style: context.type.technical.copyWith(
                              fontSize: 16,
                              color: context.player.foregroundSecondary,
                            ),
                          ),
                        TextSpan(text: heading),
                      ],
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.type.subtitle.copyWith(
                      color: context.player.foreground,
                    ),
                  ),
                ),
              if (onClose != null)
                Consumer(
                  builder: (context, ref, _) => ValueListenableBuilder(
                    valueListenable: ref
                        .watch(continuityHostProvider)
                        .destination,
                    builder: (context, name, _) => name == null
                        ? const SizedBox.shrink()
                        : Text(
                            'Continued on $name',
                            style: context.type.bodySmall.copyWith(
                              color: context.player.foregroundSecondary,
                            ),
                          ),
                  ),
                ),
              if (onClose != null && layout.stackedStats)
                TorrentStats(status: stream, dense: true),
            ],
          ),
        ),
        const SizedBox(width: Space.s16),
        // Sized by the player, not the window. Too narrow, the title
        // keeps the room.
        if (onClose != null && !layout.stackedStats)
          SizedBox(
            height: PlayerMetrics.control,
            child: TorrentStats(status: stream, compact: layout.compactStats),
          ),
        const SizedBox(width: Space.s8),
        if (devicePicker case final picker?) ...[
          picker,
          const SizedBox(width: Space.s8),
        ],
        if (item != null && !panelOpen) ...[
          ValueListenableBuilder(
            valueListenable: stream,
            builder: (context, status, _) => DownloadButton(
              item: item,
              playing: onClose != null,
              playingFrom: status?.peer,
            ),
          ),
          const SizedBox(width: Space.s8),
        ],
        if (onClose != null)
          _BarButton(
            icon: Icons.close_rounded,
            tooltip: 'Stop and close (Shift X)',
            onPressed: panelOpen ? null : onClose,
          ),
      ],
    );
  }
}

/// Over the picture, the outlined circle used on artwork elsewhere; on a
/// floating light bar, the flat player control.
class _BarButton extends StatelessWidget {
  const _BarButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => context.player.floatingBars
      ? PlayerControl(icon: icon, tooltip: tooltip, onPressed: onPressed)
      : OverlayIconButton(icon: icon, tooltip: tooltip, onPressed: onPressed);
}
