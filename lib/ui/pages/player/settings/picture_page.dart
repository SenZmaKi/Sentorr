import 'package:flutter/material.dart';

import '../../../../settings/picture_settings.dart';
import '../../../components/interactive.dart';
import '../menu_rows.dart';
import '../local_actions.dart';
import '../player_ui.dart';
import '../step_row.dart';
import 'compatibility_row.dart';
import 'settings_nav.dart';

/// How the picture is shown and decoded.
class PicturePage extends StatelessWidget {
  const PicturePage({super.key, required this.actions, required this.nav});

  final LocalPlayerActions actions;
  final SettingsNav nav;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: actions.picture,
    builder: (context, _) {
      final picture = actions.picture;
      final canDeinterlace = actions.canDeinterlace;
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PlayerMenuHeading(shortcutLabel(context, 'Size (W)')),
          for (final size in PictureSize.values)
            PlayerMenuRow(
              icon: pictureSizeIcon(size),
              label: size.label,
              selected: size == picture.size,
              initial: size == picture.size && !nav.returned,
              onTap: () => actions.setPictureSize(size),
            ),
          const PlayerMenuHeading('Shape and quality'),
          PlayerMenuRow(
            icon: Icons.crop_16_9_rounded,
            label: 'Aspect ratio',
            value: picture.title.aspect.label,
            chevron: true,
            initial: nav.starts(PlayerSettingsPage.aspect),
            onTap: () => nav.go(PlayerSettingsPage.aspect),
          ),
          _zoom(),
          PlayerMenuRow(
            icon: Icons.blur_linear_rounded,
            label: 'Deinterlacing',
            value: canDeinterlace ? picture.deinterlacing.label : 'Unavailable',
            chevron: true,
            initial: nav.starts(PlayerSettingsPage.deinterlacing),
            onTap: canDeinterlace
                ? () => nav.go(PlayerSettingsPage.deinterlacing)
                : null,
          ),
          if (!canDeinterlace) const PlayerMenuNote(deinterlacingUnavailable),
          CompatibilityRow(
            actions: actions,
            initial: nav.starts(PlayerSettingsPage.compatibility),
            onTap: () => nav.go(PlayerSettingsPage.compatibility),
          ),
        ],
      );
    },
  );

  Widget _zoom() {
    final picture = actions.picture, zoom = picture.title.zoom;
    void Function()? to(int next) =>
        picture.titleId == null ||
            next < TitlePicture.minZoom ||
            next > TitlePicture.maxZoom ||
            next == zoom
        ? null
        : () => picture.setZoom(next);
    return PlayerStepRow(
      label: 'Zoom',
      value: '$zoom%',
      lessTooltip: 'Zoom out ${TitlePicture.zoomStep}%',
      moreTooltip: 'Zoom in ${TitlePicture.zoomStep}%',
      onLess: to(zoom - TitlePicture.zoomStep),
      onMore: to(zoom + TitlePicture.zoomStep),
      onReset: to(TitlePicture.minZoom),
    );
  }
}

const deinterlacingUnavailable =
    'Deinterlacing does not work with the hardware decoder in use. To use it, '
    'choose Hardware copy or Software in Video compatibility.';
