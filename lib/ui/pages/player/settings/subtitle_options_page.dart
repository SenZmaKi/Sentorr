import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../player/subtitle_rendering.dart';
import '../../../../settings/notifier.dart';
import '../../../../settings/streaming_settings.dart';
import '../../../shared/theme/theme.dart';
import '../delay_row.dart';
import '../menu_rows.dart';
import '../picture_subtitles_notice.dart';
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
        if (actions.local case final local?) ...[
          PictureSubtitlesNotice(actions: local),
          SubtitleAppearance(rendering: local.engine.subtitleRendering),
        ],
      ],
    );
  }
}

/// Size, place, background and renderer, remembered for every video on this
/// device. Only what reaches the chosen subtitles is offered.
class SubtitleAppearance extends ConsumerWidget {
  const SubtitleAppearance({super.key, required this.rendering});

  final SubtitleRendering rendering;

  @override
  Widget build(BuildContext context, WidgetRef ref) => ListenableBuilder(
    listenable: rendering,
    builder: (context, _) => rendering.output == SubtitleOutput.unavailable
        ? const SizedBox.shrink()
        : _options(context, ref),
  );

  Widget _options(BuildContext context, WidgetRef ref) {
    final (style, renderer) = ref.watch(
      settingsProvider.select(
        (s) => (s.streaming.subtitleStyle, s.streaming.subtitleRenderer),
      ),
    );
    final output = rendering.output;
    // The app draws everything in its own look, whatever the file says.
    final background = output == SubtitleOutput.app || rendering.hasBackground;
    // From the style as it is by then, so quick presses add up.
    void edit(StreamingSettings Function(StreamingSettings s) next) => ref
        .read(settingsProvider.notifier)
        .update((s) => s.copyWith(streaming: next(s.streaming)));
    void change(SubtitleStyle Function(SubtitleStyle style) next) =>
        edit((s) => s.copyWith(subtitleStyle: next(s.subtitleStyle)));
    const defaults = SubtitleStyle();
    // A background that is not offered is not reset either.
    SubtitleStyle usual(SubtitleStyle s) =>
        background ? defaults : defaults.copyWith(background: s.background);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const PlayerMenuHeading('Appearance'),
        if (output == SubtitleOutput.app)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              Space.s12,
              Space.s4,
              Space.s12,
              Space.s8,
            ),
            child: SubtitleSample(style),
          ),
        if (!background)
          PlayerMenuNote(
            rendering.format == SubtitleFormat.image
                ? 'These subtitles are pictures, so their background cannot '
                      'be changed.'
                : 'These subtitles have their own look. Lines placed by the '
                      'file stay where they are.',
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
          onReset: style.scale == defaults.scale
              ? null
              : () => change((s) => s.copyWith(scale: defaults.scale)),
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
          onReset: style.position == defaults.position
              ? null
              : () => change((s) => s.copyWith(position: defaults.position)),
        ),
        if (background) ...[
          const PlayerMenuHeading('Background'),
          for (final background in SubtitleBackground.values)
            PlayerMenuRow(
              label: background.label,
              selected: style.background == background,
              // Not where a remote starts: the page has more above.
              initial: false,
              onTap: () => change((s) => s.copyWith(background: background)),
            ),
        ],
        // Only mpv can draw pictures, so there is nothing to choose.
        if (rendering.format != SubtitleFormat.image) ...[
          const PlayerMenuHeading('Renderer'),
          for (final choice in SubtitleRenderer.values)
            PlayerMenuRow(
              label: choice == SubtitleRenderer.auto && choice == renderer
                  ? '${choice.label} (${output.label})'
                  : choice.label,
              selected: renderer == choice,
              initial: false,
              onTap: () => edit((s) => s.copyWith(subtitleRenderer: choice)),
            ),
          if (rendering.forcedToApp && renderer == SubtitleRenderer.native)
            const PlayerMenuNote(
              'Direct surface cannot show native subtitles, so the app is '
              'drawing them.',
            ),
        ],
        if (style != usual(style))
          PlayerMenuRow(
            icon: Icons.restart_alt_rounded,
            label: 'Reset appearance',
            onTap: () => change(usual),
          ),
      ],
    );
  }
}
