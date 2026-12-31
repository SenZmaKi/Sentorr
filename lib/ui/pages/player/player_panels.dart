import 'package:flutter/widgets.dart';

import '../../../player/engine.dart';
import '../../../player/session.dart';
import '../../../player/queue_builder.dart';
import '../../shared/theme/theme.dart';
import 'episodes_panel.dart';
import 'panel_slot.dart';
import 'player_actions.dart';
import 'player_ui.dart';
import 'queue_panel_placeholder.dart';
import 'settings_menu.dart';
import 'torrents_panel.dart';

/// Room for a television's larger text beside each setting's value.
const _menuWidthRemote = 360.0;

/// The open panel's content and preferred width, wherever it is placed:
/// floating or as a sheet in [PanelSlot], or docked beside the picture.
/// Null when no panel is open or the open one has nothing to show.
SlotPanel? openPlayerPanel({
  required PlayerUi ui,
  required PlayerSession session,
  required PlaybackEngine engine,
  required PlayerActions actions,
}) {
  final queue = session.queue;
  return switch (ui.panel) {
    PlayerPanel.settings => (
      width: ui.remote ? _menuWidthRemote : PlayerMetrics.menuWidth,
      child: SettingsMenu(
        key: const ValueKey('settings'),
        player: engine.player,
        actions: actions,
      ),
    ),
    PlayerPanel.queue when queue != null => (
      width: PlayerMetrics.queueWidth,
      child: EpisodesPanel(
        key: const ValueKey('queue'),
        queue: queue,
        onJump: actions.jump,
        onBrowse: actions.minimize,
        onClose: ui.closePanel,
      ),
    ),
    PlayerPanel.queue => (
      width: PlayerMetrics.queueWidth,
      child: QueuePanelPlaceholder(
        title: session.request.subject.title,
        episodes:
            session.request is PlayEpisode ||
            session.request.subject.canHaveEpisodes == true,
        failed: session.error != null,
        onClose: ui.closePanel,
        onRetry: actions.session.retryNext,
      ),
    ),
    PlayerPanel.torrents when session.current != null => (
      width: PlayerMetrics.torrentsWidth,
      child: TorrentsPanel(
        key: ValueKey('torrents ${session.current!.id}'),
        item: session.current!,
        status: engine.streaming.status,
        onSwitch: (torrent, options) =>
            actions.switchTorrent(torrent, options: options),
        onClose: ui.closePanel,
      ),
    ),
    _ => null,
  };
}
