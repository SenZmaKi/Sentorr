import 'package:flutter/material.dart';

import '../../../shared/theme/theme.dart';

/// Darkens the picture behind the heading and the deck, clear in between.
class DeckScrim extends StatelessWidget {
  const DeckScrim({super.key});

  @override
  Widget build(BuildContext context) {
    final shade = context.player.artworkFade.last;
    return IgnorePointer(
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            stops: const [0, 0.3, 0.55, 1],
            colors: [
              shade.withValues(alpha: 0.6),
              shade.withValues(alpha: 0),
              shade.withValues(alpha: 0),
              shade.withValues(alpha: 0.85),
            ],
          ),
        ),
      ),
    );
  }
}
