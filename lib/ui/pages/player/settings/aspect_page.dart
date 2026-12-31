import 'package:flutter/material.dart';

import '../../../../settings/picture_settings.dart';
import '../menu_rows.dart';
import '../player_actions.dart';
import 'settings_nav.dart';

/// The shape to show this movie or series in.
class AspectPage extends StatelessWidget {
  const AspectPage({super.key, required this.actions, required this.nav});

  final PlayerActions actions;
  final SettingsNav nav;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: actions.picture,
    builder: (context, _) {
      final picture = actions.picture;
      final series = actions.engine.streaming.item?.isEpisode ?? false;
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PlayerMenuHeader(title: 'Aspect ratio', onBack: nav.back),
          for (final aspect in PictureAspect.values)
            PlayerMenuRow(
              label: aspect.label,
              selected: aspect == picture.title.aspect,
              onTap: picture.titleId == null
                  ? null
                  : () => picture.setAspect(aspect),
            ),
          PlayerMenuNote(
            'For a video that looks squashed or stretched. Remembered for this '
            '${series ? 'series' : 'movie'}.',
          ),
        ],
      );
    },
  );
}
