import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';

import '../menu_rows.dart';
import '../player_actions.dart';
import '../player_value.dart';
import 'settings_nav.dart';

class SpeedPage extends StatelessWidget {
  const SpeedPage({
    super.key,
    required this.player,
    required this.actions,
    required this.nav,
  });

  final Player player;
  final PlayerActions actions;
  final SettingsNav nav;

  @override
  Widget build(BuildContext context) => PlayerValue(
    stream: player.stream.rate,
    initial: player.state.rate,
    builder: (context, rate) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        PlayerMenuHeader(title: 'Playback speed', onBack: nav.back),
        for (final r in PlayerActions.rates)
          PlayerMenuRow(
            label: rateLabel(r),
            selected: (r - rate).abs() < 0.001,
            onTap: () => actions.setRate(r),
          ),
      ],
    ),
  );
}
