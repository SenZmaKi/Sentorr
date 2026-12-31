import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';

import '../../../../player/playback_speed.dart';
import '../menu_rows.dart';
import '../player_actions.dart';
import '../player_value.dart';
import '../step_row.dart';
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

  VoidCallback? _to(double? rate) =>
      rate == null ? null : () => actions.setRate(rate);

  @override
  Widget build(BuildContext context) => PlayerValue(
    stream: player.stream.rate,
    initial: player.state.rate,
    builder: (context, rate) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        PlayerMenuHeader(title: 'Playback speed', onBack: nav.back),
        PlayerStepRow(
          label: 'Speed',
          value: PlaybackSpeed.amount(rate),
          lessTooltip: 'Slower by 0.05×',
          moreTooltip: 'Faster by 0.05×',
          initial: !PlaybackSpeed.isPreset(rate),
          onLess: _to(PlaybackSpeed.step(rate, -1)),
          onMore: _to(PlaybackSpeed.step(rate, 1)),
          onReset: PlaybackSpeed.same(rate, 1) ? null : _to(1),
        ),
        for (final r in PlaybackSpeed.presets)
          PlayerMenuRow(
            label: rateLabel(r),
            selected: PlaybackSpeed.same(r, rate),
            onTap: () => actions.setRate(r),
          ),
      ],
    ),
  );
}
