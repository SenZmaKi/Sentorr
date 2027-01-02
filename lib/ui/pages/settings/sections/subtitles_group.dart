import 'package:flutter/material.dart';

import '../../../../player/track_labels.dart';
import '../../../../settings/models.dart';
import '../../../components/toggle.dart';
import '../../../shared/theme/theme.dart';
import '../../player/subtitle_sample.dart';
import '../settings_controls.dart';
import '../settings_group.dart';

/// When subtitles show, in which language, and how they look.
class SubtitlesGroup extends StatelessWidget {
  const SubtitlesGroup({super.key, required this.settings, required this.edit});

  final StreamingSettings settings;
  final void Function(StreamingSettings Function(StreamingSettings)) edit;

  @override
  Widget build(BuildContext context) {
    final s = settings;
    final style = s.subtitleStyle;
    void change(SubtitleStyle Function(SubtitleStyle) next) =>
        edit((s) => s.copyWith(subtitleStyle: next(s.subtitleStyle)));
    return SettingsGroup(
      title: 'Subtitles',
      keywords: 'captions',
      children: [
        SettingsTile(
          icon: Icons.closed_caption_outlined,
          title: 'Enable captions by default',
          subtitle: 'Applies when playback starts. You can change captions in the player',
          keywords: 'subtitles captions on off show hide cc',
          trailing: SToggle(
            value: s.captionsEnabled,
            semanticLabel: 'Enable captions by default',
            onChanged: (v) => edit((s) => s.copyWith(captionsEnabled: v)),
          ),
        ),
        SettingsTile(
          icon: Icons.translate_rounded,
          title: 'Preferred subtitle language',
          subtitle: 'Used when captions are enabled. Falls back to the first available track',
          keywords: 'captions subtitles automatic language',
          trailing: ChoiceField<String>(
            value: s.subtitleLanguage,
            options: {
              '',
              ...subtitleLanguages,
              if (s.subtitleLanguage.isNotEmpty) s.subtitleLanguage,
            }.toList(),
            labelOf: (language) => language.isEmpty ? 'Any language' : language,
            semanticLabel: 'Preferred subtitle language',
            onChanged: (language) =>
                edit((s) => s.copyWith(subtitleLanguage: language)),
          ),
        ),
        SettingsTile(
          icon: Icons.format_size_rounded,
          title: 'Subtitle size',
          subtitle: 'Follows the height of the picture',
          keywords: 'captions text font larger smaller appearance style',
          trailing: ChoiceField<int>(
            value: style.scale,
            options: _with(style.scale, [
              for (
                var n = SubtitleStyle.minScale;
                n <= SubtitleStyle.maxScale;
                n += SubtitleStyle.scaleStep
              )
                n,
            ]),
            labelOf: (scale) => '$scale%',
            semanticLabel: 'Subtitle size',
            onChanged: (n) => change((p) => p.copyWith(scale: n)),
          ),
        ),
        SettingsTile(
          icon: Icons.vertical_align_bottom_rounded,
          title: 'Subtitle position',
          subtitle: 'How far above their usual place subtitles sit',
          keywords: 'captions higher raise bottom appearance style move',
          trailing: ChoiceField<int>(
            value: style.position,
            options: _with(style.position, [
              for (
                var n = SubtitleStyle.highest;
                n <= SubtitleStyle.lowest;
                n += SubtitleStyle.positionStep
              )
                n,
            ]).reversed.toList(),
            labelOf: SubtitleStyle.positionLabel,
            semanticLabel: 'Subtitle position',
            onChanged: (n) => change((p) => p.copyWith(position: n)),
          ),
        ),
        SettingsTile(
          icon: Icons.subtitles_outlined,
          title: 'Subtitle background',
          subtitle: 'What keeps plain text legible over the picture',
          keywords: 'captions box outline shadow appearance style color colour',
          below: Padding(
            padding: const EdgeInsets.only(top: Space.s4),
            child: SubtitleSample(style),
          ),
          trailing: ChoiceField<SubtitleBackground>(
            value: style.background,
            options: SubtitleBackground.values,
            labelOf: (background) => background.label,
            semanticLabel: 'Subtitle background',
            onChanged: (b) => change((p) => p.copyWith(background: b)),
          ),
        ),
        SettingsTile(
          icon: Icons.brush_outlined,
          title: 'Subtitle renderer',
          subtitle:
              'Auto keeps the look of styled subtitles (ASS) and draws plain '
              'text in the app. Direct surface always uses the app',
          keywords: 'captions native mpv libass flutter ass ssa pgs draw',
          trailing: ChoiceField<SubtitleRenderer>(
            value: s.subtitleRenderer,
            options: SubtitleRenderer.values,
            labelOf: (renderer) => renderer.label,
            semanticLabel: 'Subtitle renderer',
            onChanged: (r) => edit((s) => s.copyWith(subtitleRenderer: r)),
          ),
        ),
      ],
    );
  }
}

/// [steps], with a saved [value] that falls between them.
List<int> _with(int value, List<int> steps) =>
    steps.contains(value) ? steps : ([...steps, value]..sort());
