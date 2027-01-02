import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../../imdb/models.dart';
import '../../../../player/models.dart';
import '../../../../player/stream/torrent_playback.dart';
import '../../../components/devices/move_button.dart';
import '../../../components/player_control.dart';
import '../../../components/title_link.dart';
import '../../../shared/theme/theme.dart';
import '../../../shared/title_format.dart';
import '../player_layout.dart';
import '../player_ui.dart';
import '../torrent_stats.dart';
import 'deck_edges.dart';

/// What is playing, across the top: its name first, then where it belongs. A
/// remote has nothing to press here; its buttons are all in the deck.
class DeckHeading extends StatelessWidget {
  const DeckHeading({
    super.key,
    required this.item,
    required this.fallbackTitle,
    required this.stream,
    required this.onBack,
    required this.onClose,
  });

  final PlaybackItem? item;

  /// Shown while the first item is still being resolved.
  final String fallbackTitle;

  /// The torrent behind the picture; null when that is elsewhere.
  final ValueListenable<StreamStatus?>? stream;

  /// Docks the player.
  final VoidCallback onBack;

  /// Stops playback, for a pointer: a finger finds it under More and a remote
  /// has Back. Null for playback elsewhere, which has its own button.
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final item = this.item, stream = this.stream;
    final player = context.player, layout = context.playerLayout;
    final ui = PlayerUiScope.of(context);
    // A panel's own close button would be a slip away.
    final panelOpen = ui.fullscreen && ui.panel != PlayerPanel.none;
    final about = item == null
        ? null
        : item.isEpisode
        ? '${item.series!.title} · ${episodeCode(item.season, item.episode)}'
        : [kindLabel(item.title), ?yearLabel(item.title)].join(' · ');
    final name = Text(
      item?.name ?? fallbackTitle,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: (layout.handheld ? context.type.subtitle : context.type.title)
          .copyWith(color: player.foreground),
    );
    return MouseRegion(
      onEnter: (_) => ui.hovering = true,
      onExit: (_) => ui.hovering = false,
      child: Padding(
        padding: deckEdges(context).copyWith(bottom: 0),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!layout.remote) ...[
              PlayerControl(
                icon: Icons.keyboard_arrow_down_rounded,
                tooltip: stream == null
                    ? 'Back to browsing (i)'
                    : 'Keep watching while browsing (i)',
                fill: player.controlGroup,
                onPressed: panelOpen ? null : onBack,
              ),
              const SizedBox(width: Space.s16),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (item == null || !layout.input.canHover)
                    name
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
                      child: name,
                    ),
                  if (about != null)
                    Text(
                      about,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.type.label.copyWith(
                        color: player.foregroundSecondary,
                      ),
                    ),
                  if (stream != null && layout.stackedStats)
                    TorrentStats(status: stream, dense: true),
                ],
              ),
            ),
            const SizedBox(width: Space.s16),
            if (stream != null && !layout.stackedStats)
              SizedBox(
                height: layout.remote ? Space.s32 : PlayerMetrics.control,
                child: TorrentStats(
                  status: stream,
                  compact: layout.compactStats,
                ),
              ),
            if (!layout.remote)
              const MoveButton(
                inPlayer: true,
                padding: EdgeInsets.only(left: Space.s8),
              ),
            if (onClose != null) ...[
              const SizedBox(width: Space.s8),
              PlayerControl(
                icon: Icons.close_rounded,
                tooltip: 'Stop and close (Shift X)',
                fill: player.controlGroup,
                onPressed: panelOpen ? null : onClose,
              ),
            ],
          ],
        ),
      ),
    );
  }
}
