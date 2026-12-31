import 'package:flutter/material.dart';

import '../../../player/volume_ceiling.dart';
import '../../components/player_control.dart';
import '../../shared/theme/theme.dart';
import 'player_actions.dart';

/// The other device's volume, in sight on a phone, whose bar has no room for
/// it. Goes to its normal level; Settings turns it up further.
class ElsewhereVolume extends StatefulWidget {
  const ElsewhereVolume({
    super.key,
    required this.actions,
    required this.enabled,
  });

  /// The narrowest it fits, with large text.
  static const least = 240.0;

  final PlayerActions actions;
  final bool enabled;

  @override
  State<ElsewhereVolume> createState() => _ElsewhereVolumeState();
}

class _ElsewhereVolumeState extends State<ElsewhereVolume> {
  static const _width = 320.0;

  final _ceiling = VolumeCeiling();

  /// The scale under the finger, which must not change beneath it.
  double? _held;

  @override
  Widget build(BuildContext context) {
    final actions = widget.actions, colors = context.player;
    return ValueListenableBuilder(
      valueListenable: actions.controls.volume,
      builder: (context, volume, _) {
        final max = _held ?? _ceiling.at(volume);
        final level = '${volume.round()}%';
        return ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: _width),
          child: Row(
            children: [
              PlayerControl(
                icon: volumeIcon(volume),
                tooltip: volume > 0 ? 'Mute' : 'Unmute',
                onPressed: widget.enabled ? actions.toggleMute : null,
              ),
              Expanded(
                child: Material(
                  type: MaterialType.transparency,
                  child: SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      activeTrackColor: colors.foreground,
                      thumbColor: colors.foreground,
                      inactiveTrackColor: colors.inactiveTrack,
                      disabledActiveTrackColor: colors.foregroundMuted,
                      disabledThumbColor: colors.foregroundMuted,
                      disabledInactiveTrackColor: colors.inactiveTrack,
                    ),
                    child: Slider(
                      value: volume.clamp(0, max).toDouble(),
                      max: max,
                      semanticFormatterCallback: (value) =>
                          'Volume ${value.round()}%',
                      onChangeStart: (_) => _held = max,
                      onChangeEnd: (_) => setState(() => _held = null),
                      onChanged: widget.enabled
                          ? (value) => actions.setVolume(value.roundToDouble())
                          : null,
                    ),
                  ),
                ),
              ),
              ExcludeSemantics(
                child: Text(
                  level,
                  style: context.type.technical.copyWith(
                    color: colors.foregroundSecondary,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
