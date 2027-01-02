import 'package:flutter/material.dart';

import '../../components/buttons.dart';
import '../../components/remote/remote.dart';
import '../../components/section_header.dart';
import '../../shared/layout/adaptive.dart';
import '../../shared/theme/theme.dart';
import 'menu_rows.dart';
import 'player_actions.dart';
import 'player_layout.dart';
import 'side_panel.dart';
import 'player_ui.dart';
import 'settings/aspect_page.dart';
import 'settings/audio_page.dart';
import 'settings/deinterlacing_page.dart';
import 'settings/picture_page.dart';
import 'settings/root_page.dart';
import 'settings/settings_nav.dart';
import 'settings/sleep_page.dart';
import 'settings/sound_page.dart';
import 'settings/speed_page.dart';
import 'settings/subtitle_options_page.dart';
import 'settings/subtitles_page.dart';
import 'video_compatibility_menu.dart';

export 'track_labels.dart' show audioLabel, subtitleLabel;

/// Player settings: a short list of categories, each a page that may lead to
/// further ones ([PlayerSettingsPage.parent]). The pages are in `settings/`.
class SettingsMenu extends StatefulWidget {
  const SettingsMenu({super.key, required this.actions});

  final PlayerActions actions;

  @override
  State<SettingsMenu> createState() => _SettingsMenuState();
}

class _SettingsMenuState extends State<SettingsMenu> {
  PlayerUi get _ui => widget.actions.ui;

  /// The page showing, and the one before it, whose row a remote returns to.
  late PlayerSettingsPage _page = _ui.settingsPage;
  PlayerSettingsPage? _left;

  @override
  void initState() {
    super.initState();
    _ui.addListener(_turned);
  }

  @override
  void dispose() {
    _ui.removeListener(_turned);
    super.dispose();
  }

  void _turned() {
    final page = _ui.settingsPage;
    if (page == _page) return;
    _left = _page;
    _page = page;
    // The row that had a remote's focus goes with its page; let go of it, so
    // the new page's first focus applies rather than an earlier control's.
    if (mounted && context.input == InputMode.remote) {
      FocusManager.instance.primaryFocus?.unfocus();
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      widget.actions.controls.captions,
      _ui,
      widget.actions.controls.delays,
      widget.actions.local?.sound,
    ]),
    builder: (context, _) => _build(context),
  );

  Widget _build(BuildContext context) {
    final layout = context.playerLayout;
    final dense = layout.handheld;
    // As tall as its rows, rather than filling the side of the picture.
    final hugs =
        layout.settingsPopup(_ui) ||
        !_ui.remote && layout.panels == PanelPlacement.bottomSheet;
    return PlayerMenuSurface(
      padding: playerPanelPadding(context),
      child: Column(
        mainAxisSize: hugs ? MainAxisSize.min : MainAxisSize.max,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _header(),
          SizedBox(height: dense ? Space.s4 : Space.s16),
          Flexible(
            fit: hugs ? FlexFit.loose : FlexFit.tight,
            // Each page's own scroll position and rows, so its first focus is
            // too.
            child: FocusScroll(
              key: ValueKey(_ui.settingsPage),
              child: Padding(
                padding: EdgeInsets.only(
                  bottom: MediaQuery.paddingOf(context).bottom,
                ),
                child: _content(),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// One line on every page, and still there as its rows scroll: what it is,
  /// the way back from it and the way out.
  Widget _header() {
    final close = SIconButton(
      icon: Icons.close_rounded,
      tooltip: 'Close settings',
      onPressed: _ui.closePanel,
    );
    if (_page.parent == null) {
      return SectionHeader(
        icon: Icons.settings_outlined,
        title: _page.title,
        tile: !context.playerLayout.handheld,
        action: close,
      );
    }
    return Row(
      children: [
        Expanded(
          child: PlayerMenuHeader(
            key: ValueKey(_page),
            title: _page.title,
            onBack: _ui.settingsBack,
          ),
        ),
        close,
      ],
    );
  }

  Widget _content() {
    final actions = widget.actions, local = actions.local;
    final nav = SettingsNav(_ui, _page, _left);
    return switch (_page) {
      PlayerSettingsPage.root => SettingsRootPage(actions: actions, nav: nav),
      PlayerSettingsPage.picture when local != null => PicturePage(
        actions: local,
        nav: nav,
      ),
      PlayerSettingsPage.aspect when local != null => AspectPage(
        actions: local,
      ),
      PlayerSettingsPage.deinterlacing when local != null => DeinterlacingPage(
        actions: local,
      ),
      PlayerSettingsPage.compatibility when local != null =>
        VideoCompatibilityMenu(actions: local),
      PlayerSettingsPage.audio => AudioPage(actions: actions, nav: nav),
      PlayerSettingsPage.volume => VolumePage(actions: actions),
      PlayerSettingsPage.audioOptions => AudioOptionsPage(
        actions: actions,
        nav: nav,
      ),
      PlayerSettingsPage.channels when local != null => ChannelsPage(
        actions: local,
      ),
      PlayerSettingsPage.outputDevice when local != null => OutputDevicePage(
        actions: local,
      ),
      PlayerSettingsPage.subtitles => SubtitlesPage(actions: actions, nav: nav),
      PlayerSettingsPage.subtitleOptions => SubtitleOptionsPage(
        actions: actions,
      ),
      PlayerSettingsPage.speed => SpeedPage(actions: actions),
      PlayerSettingsPage.sleep => const SleepPage(),
      // Nothing leads to these where the picture is not.
      PlayerSettingsPage.picture ||
      PlayerSettingsPage.aspect ||
      PlayerSettingsPage.deinterlacing ||
      PlayerSettingsPage.compatibility ||
      PlayerSettingsPage.channels ||
      PlayerSettingsPage.outputDevice => const SizedBox.shrink(),
    };
  }
}
