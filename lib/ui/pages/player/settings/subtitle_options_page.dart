import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../settings/notifier.dart';
import '../../../../settings/subtitle_style.dart';
import '../../../shared/theme/theme.dart';
import '../delay_row.dart';
import '../menu_rows.dart';
import '../player_actions.dart';
import '../step_row.dart';
import '../subtitle_sample.dart';

/// How subtitles show, whichever track they come from.
class SubtitleOptionsPage extends StatelessWidget {
  const SubtitleOptionsPage({super.key, required this.actions});

  final PlayerActions actions;

  @override
  Widget build(BuildContext context) {
    final delays = actions.controls.delays.value;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DelayRow(
          label: 'Subtitle delay',
          value: delays.captions,
          remembered: delays.remembered,
          onChanged: actions.controls.setCaptionDelay,
        ),
        // Each device draws captions its own way.
        if (actions.local != null) const SubtitleAppearance(),
      ],
    );
  }
}

/// Size, place and background, remembered for every video on this device.
class SubtitleAppearance extends ConsumerWidget {
  const SubtitleAppearance({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final style = ref.watch(
      settingsProvider.select((s) => s.streaming.subtitleStyle),
    );
    // From the style as it is by then, so quick presses add up.
    void change(SubtitleStyle Function(SubtitleStyle style) next) => ref
        .read(settingsProvider.notifier)
        .update(
          (s) => s.copyWith(
            streaming: s.streaming.copyWith(
              subtitleStyle: next(s.streaming.subtitleStyle),
            ),
          ),
        );
    const usual = SubtitleStyle();
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const PlayerMenuHeading('Appearance'),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            Space.s12,
            Space.s4,
            Space.s12,
            Space.s8,
          ),
          child: SubtitleSample(style),
        ),
        PlayerStepRow(
          label: 'Size',
          value: '${style.scale}%',
          lessTooltip: 'Smaller subtitles',
          moreTooltip: 'Larger subtitles',
          onLess: style.scale > SubtitleStyle.minScale
              ? () => change((s) => s.resized(-1))
              : null,
          onMore: style.scale < SubtitleStyle.maxScale
              ? () => change((s) => s.resized(1))
              : null,
          onReset: style.scale == usual.scale
              ? null
              : () => change((s) => s.copyWith(scale: usual.scale)),
        ),
        PlayerStepRow(
          label: 'Position',
          value: SubtitleStyle.positionLabel(style.position),
          lessTooltip: 'Lower subtitles',
          moreTooltip: 'Raise subtitles',
          onLess: style.position < SubtitleStyle.lowest
              ? () => change((s) => s.raisedBy(-1))
              : null,
          onMore: style.position > SubtitleStyle.highest
              ? () => change((s) => s.raisedBy(1))
              : null,
          onReset: style.position == usual.position
              ? null
              : () => change((s) => s.copyWith(position: usual.position)),
        ),
        const PlayerMenuHeading('Background'),
        for (final background in SubtitleBackground.values)
          PlayerMenuRow(
            label: background.label,
            selected: style.background == background,
            // Not where a remote starts: the page has more above.
            initial: false,
            onTap: () => change((s) => s.copyWith(background: background)),
          ),
        if (style != usual)
          PlayerMenuRow(
            icon: Icons.restart_alt_rounded,
            label: 'Reset appearance',
            onTap: () => change((_) => usual),
          ),
      ],
    );
  }
}
