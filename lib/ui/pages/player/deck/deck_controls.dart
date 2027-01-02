import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../player/session.dart';
import '../../../shared/screen_rotation.dart';
import '../../../shared/theme/theme.dart';
import '../../../shared/title_route.dart';
import '../player_actions.dart';
import '../player_layout.dart';
import '../player_ui.dart';
import '../queue_list.dart';
import '../remote_focus.dart';
import '../remote_scope.dart';
import '../volume_control.dart';
import 'deck_actions.dart';
import 'deck_fit.dart';
import 'deck_group.dart';
import 'deck_transport.dart';

/// Transport in the middle, where it is found without looking; what this is
/// and what else there is to watch lead, what can be done about it trails.
class DeckControls extends ConsumerWidget {
  const DeckControls({super.key, required this.session, required this.actions});

  final PlayerSession session;
  final PlayerActions actions;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final layout = context.playerLayout;
    final ui = PlayerUiScope.of(context);
    final item = session.current, queue = session.queue;
    final VoidCallback? details = item == null
        ? null
        : () {
            actions.minimize();
            ref.openTitle(
              item.series ?? item.title,
              season: item.season,
              episodeId: item.isEpisode ? item.id : null,
            );
          };
    final queued = queue != null || session.resolving;
    final queueName = sessionQueueLabel(session);

    Widget volume(double spare) => DeckGroup(
      children: [
        ValueListenableBuilder(
          valueListenable: actions.controls.volume,
          builder: (context, level, _) =>
              VolumeControl(volume: level, actions: actions, spare: spare),
        ),
      ],
    );
    const volumeWidth = PlayerMetrics.control + DeckGroup.ends;

    /// What leads in [width], dropping the words that do not fit.
    Widget leading(double width, {bool withDetails = true}) {
      final withVolume = withDetails && layout.input.canHover;
      final left = width - (withVolume ? volumeWidth + deckGap : 0);
      // Words give way to the slider.
      final room = left - (withVolume ? VolumeControl.slider : 0);
      final info = withDetails && details != null;
      final wide = DeckButton.widthOf(context, queueName);
      final words = DeckButton.widthOf(context, _details);
      final icon = deckHeight(context);
      final queueWords = wide + (info ? deckGap + icon : 0) <= room;
      final infoWords = (queued ? wide + deckGap : 0) + words <= room;
      final used =
          (queued ? (queueWords ? wide : icon) : 0) +
          (info ? (infoWords ? words : icon) + (queued ? deckGap : 0) : 0);
      return Row(
        mainAxisSize: MainAxisSize.min,
        spacing: deckGap,
        children: [
          if (queued)
            RemoteAnchor(
              RemoteSpot.episodes,
              child: DeckButton(
                icon: queueIcon(queueName),
                label: queueName,
                semanticLabel: queue == null
                    ? 'Loading $queueName'
                    : '$queueName, show queue',
                labelled: queueWords,
                onPressed: () => ui.toggle(PlayerPanel.queue),
              ),
            ),
          if (info)
            DeckButton(
              icon: Icons.info_outline_rounded,
              label: _details,
              labelled: infoWords,
              onPressed: details,
            ),
          // Last, as its slider opens into what room is left.
          if (withVolume) volume(left - used),
        ],
      );
    }

    final transport = DeckTransport(
      actions: actions,
      queue: queue,
      resolving: session.resolving,
    );
    final row = LayoutBuilder(
      builder: (context, box) {
        final side = (box.maxWidth - DeckTransport.width) / 2 - Space.s16;
        final least = DeckActions.least(
          session,
          actions,
          touch: layout.input.isTouch,
        );
        // Beside a sidebar, or while growing out of the docked card, even a
        // wide player's deck can be too narrow for one row.
        if (!layout.stacked && side >= least) {
          return Row(
            children: [
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: leading(side),
                ),
              ),
              transport,
              Expanded(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: DeckActions(
                    width: side,
                    session: session,
                    actions: actions,
                  ),
                ),
              ),
            ],
          );
        }
        final canTurn =
            actions.local != null && ScreenRotation.supported(context);
        return Column(
          mainAxisSize: MainAxisSize.min,
          spacing: Space.s12,
          children: [
            Row(
              children: [
                Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: DeckButton(
                      icon: Icons.info_outline_rounded,
                      label: _details,
                      labelled: false,
                      onPressed: details,
                    ),
                  ),
                ),
                transport,
                Expanded(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: canTurn
                        ? DeckButton(
                            icon: Icons.screen_rotation_rounded,
                            label: 'Rotate',
                            labelled: false,
                            onPressed: () => actions.rotate(
                              MediaQuery.orientationOf(context),
                            ),
                          )
                        : layout.input.canHover
                        ? volume(side - volumeWidth)
                        : null,
                  ),
                ),
              ],
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                leading(box.maxWidth - least - Space.s8, withDetails: false),
                DeckActions(
                  width: least,
                  stacked: true,
                  session: session,
                  actions: actions,
                ),
              ],
            ),
          ],
        );
      },
    );
    final remote = PlayerRemoteScope.maybeOf(context);
    return remote == null
        ? row
        : Focus(
            focusNode: remote.focus.buttons,
            includeSemantics: false,
            child: row,
          );
  }

  static const _details = 'Details';
}
