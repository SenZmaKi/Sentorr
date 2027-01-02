import 'package:flutter/material.dart';

import '../../../../player/session.dart';
import '../player_actions.dart';
import '../player_ui.dart';
import 'deck_controls.dart';
import 'deck_edges.dart';
import 'deck_timeline.dart';

/// The controls along the bottom, the same for a mouse, a finger and a TV
/// remote: the timeline, then transport in the middle with related controls in
/// groups beside it. Tells [PlayerUi.deckExtent] how much of the picture that
/// takes, for what has to stay clear of it.
class PlayerDeck extends StatefulWidget {
  const PlayerDeck({super.key, required this.session, required this.actions});

  final PlayerSession session;
  final PlayerActions actions;

  @override
  State<PlayerDeck> createState() => _PlayerDeckState();
}

class _PlayerDeckState extends State<PlayerDeck> {
  void _measure() => WidgetsBinding.instance.addPostFrameCallback((_) {
    final height = mounted ? context.size?.height : null;
    if (height != null) widget.actions.ui.deckExtent = height;
  });

  @override
  Widget build(BuildContext context) {
    final ui = widget.actions.ui;
    _measure();
    return MouseRegion(
      onEnter: (_) => ui.hovering = true,
      onExit: (_) => ui.hovering = false,
      child: Padding(
        padding: deckEdges(context).copyWith(top: 0),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DeckTimeline(actions: widget.actions),
            DeckControls(session: widget.session, actions: widget.actions),
          ],
        ),
      ),
    );
  }
}
