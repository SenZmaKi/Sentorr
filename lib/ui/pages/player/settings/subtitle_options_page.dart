import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../settings/notifier.dart';
import '../../../../settings/subtitle_style.dart';
import '../../../shared/theme/theme.dart';
import '../caption_text.dart';
import '../delay_row.dart';
import '../menu_rows.dart';
import '../player_actions.dart';
import '../step_row.dart';
import 'settings_nav.dart';

/// How subtitles show, whichever track they come from.
class SubtitleOptionsPage extends StatelessWidget {
  const SubtitleOptionsPage({
    super.key,
    required this.actions,
    required this.nav,
  });

  final PlayerActions actions;
  final SettingsNav nav;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      PlayerMenuHeader(title: 'Subtitle options', onBack: nav.back),
      DelayRow(
        label: 'Subtitle delay',
        value: actions.delay.subtitles,
        remembered: actions.delay.remembers,
        onChanged: actions.delay.setSubtitles,
      ),
      const SubtitleAppearance(),
    ],
  );
}

/// Size, place and background, remembered for every video on this device.
class SubtitleAppearance extends ConsumerWidget {
  const SubtitleAppearance({super.key});

  static String _name(SubtitleBackground background) => switch (background) {
    SubtitleBackground.box => 'Box',
    SubtitleBackground.outline => 'Outline',
    SubtitleBackground.none => 'None',
  };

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
        _Sample(style),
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
          value: style.raised == 0 ? 'Bottom' : '+${style.raised}%',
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
            label: _name(background),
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

/// A caption over a stand-in for the picture, since settings may cover the
/// real one, and nobody may be speaking.
class _Sample extends StatelessWidget {
  const _Sample(this.style);

  final SubtitleStyle style;

  static const _size = 14.0;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Container(
      height: Space.s64,
      margin: const EdgeInsets.fromLTRB(
        Space.s12,
        Space.s4,
        Space.s12,
        Space.s8,
      ),
      padding: const EdgeInsets.symmetric(horizontal: Space.s8),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: OverlayColors.inactiveTrack,
        borderRadius: BorderRadius.circular(Radii.control),
      ),
      // Large text on a narrow panel still shows whole.
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: CaptionText(
          'Subtitle sample',
          size: _size * style.scale / 100,
          background: style.background,
        ),
      ),
    ),
  );
}
