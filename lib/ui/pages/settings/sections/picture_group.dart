import 'package:flutter/material.dart';

import '../../../../settings/models.dart';
import '../../../../settings/picture_settings.dart';
import '../settings_controls.dart';
import '../settings_group.dart';

/// How the picture fills the screen, for every video.
class PictureGroup extends StatelessWidget {
  const PictureGroup({super.key, required this.settings, required this.edit});

  final StreamingSettings settings;
  final void Function(StreamingSettings Function(StreamingSettings)) edit;

  @override
  Widget build(BuildContext context) {
    final s = settings;
    final picture = s.playback.picture;
    void change(PictureSettings Function(PictureSettings) next) => edit(
      (s) => s.copyWith(
        playback: s.playback.copyWith(picture: next(s.playback.picture)),
      ),
    );
    return SettingsGroup(
      title: 'Picture',
      keywords: 'video image',
      description: 'Used for every video, and the same as in the player',
      children: [
        SettingsTile(
          icon: Icons.fit_screen_outlined,
          title: 'Picture size',
          subtitle: 'Fit shows all of it. Fill crops it to remove black bars. Stretch changes its shape',
          keywords:
              'crop zoom black bars aspect ratio fullscreen default '
              'fit fill stretch widescreen',
          trailing: ChoiceField<PictureSize>(
            value: picture.size,
            options: PictureSize.values,
            labelOf: (size) => size.label,
            semanticLabel: 'Picture size',
            onChanged: (size) => change((p) => p.copyWith(size: size)),
          ),
        ),
        SettingsTile(
          icon: Icons.deblur_rounded,
          title: 'Deinterlacing',
          subtitle: 'Removes comb-like lines from older broadcasts and discs. On can soften other video',
          disabledBecause: s.videoCompatibility.resolve().canDeinterlace
              ? null
              : 'Does not work with the video decoder in use. Choose Hardware copy or Software in Video compatibility',
          keywords: 'interlaced tv dvd lines combing',
          trailing: ChoiceField<Deinterlacing>(
            value: picture.deinterlacing,
            options: Deinterlacing.values,
            labelOf: (choice) => choice.label,
            semanticLabel: 'Deinterlacing',
            onChanged: (choice) =>
                change((p) => p.copyWith(deinterlacing: choice)),
          ),
        ),
      ],
    );
  }
}
