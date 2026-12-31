import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:sentorr/player/sound.dart';
import 'package:sentorr/settings/sound_settings.dart';
import 'package:sentorr/ui/components/scrolling_text.dart';
import 'package:sentorr/ui/pages/player/player_actions.dart';
import 'package:sentorr/ui/pages/player/player_ui.dart';
import 'package:sentorr/ui/pages/player/settings/settings_nav.dart';
import 'package:sentorr/ui/pages/player/settings/sound_page.dart';
import 'package:sentorr/ui/shared/theme/theme.dart';

import '../support/sound_player.dart';

const _long = 'Digital Audio (S/PDIF) on High Definition Audio Device (Rear)';

class _Actions implements PlayerActions {
  _Actions(this.sound);
  @override
  final PlaybackSound sound;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late SoundPlayer native;
  late PlaybackSound sound;
  late PlayerUi ui;

  Future<void> pump(
    WidgetTester tester,
    PlayerSettingsPage page, {
    SoundSettings settings = const SoundSettings(),
    TargetPlatform platform = TargetPlatform.windows,
    bool spdif = true,
  }) async {
    native = SoundPlayer()
      ..devices(const [
        AudioDevice('wasapi/pc', 'Speakers'),
        AudioDevice('wasapi/spdif', _long),
      ]);
    sound = PlaybackSound(
      Player(platformPlayer: native),
      settings,
      null,
      platform: platform,
      spdif: () => spdif,
    );
    ui = PlayerUi();
    addTearDown(() {
      sound.dispose();
      ui.dispose();
    });
    final actions = _Actions(sound);
    final nav = SettingsNav(ui, page, null);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildSentorrTheme(Brightness.dark),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: child!,
        ),
        home: Scaffold(
          body: SizedBox(
            width: 320,
            child: SingleChildScrollView(
              child: ListenableBuilder(
                listenable: sound,
                builder: (context, _) => switch (page) {
                  PlayerSettingsPage.channels => ChannelsPage(
                    actions: actions,
                    nav: nav,
                  ),
                  PlayerSettingsPage.outputDevice => OutputDevicePage(
                    actions: actions,
                    nav: nav,
                  ),
                  _ => SoundRows(actions: actions, nav: nav),
                },
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('Night mode is switched on, and pages lead on', (tester) async {
    await pump(tester, PlayerSettingsPage.audioOptions);
    await tester.tap(find.text('Night mode'));
    await tester.pumpAndSettle();
    expect(sound.nightMode, isTrue);
    await tester.tap(find.text('Channels'));
    expect(ui.settingsPage, PlayerSettingsPage.channels);
    await tester.tap(find.text('Output device'));
    expect(ui.settingsPage, PlayerSettingsPage.outputDevice);
  });

  testWidgets('a phone has no output device to choose', (tester) async {
    await pump(
      tester,
      PlayerSettingsPage.audioOptions,
      platform: TargetPlatform.android,
    );
    expect(find.text('Channels'), findsOneWidget);
    expect(find.text('Output device'), findsNothing);
  });

  testWidgets('passthrough says what holds it back', (tester) async {
    await pump(tester, PlayerSettingsPage.channels);
    await tester.tap(find.text('Surround to receiver'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Your receiver decodes'), findsOneWidget);
    await native.setVolume(80);
    await native.setRate(1.5);
    await tester.pumpAndSettle();
    expect(
      find.textContaining(
        'set the volume to 100% and set the speed to Normal.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('passthrough is left out where it cannot work', (tester) async {
    await pump(
      tester,
      PlayerSettingsPage.channels,
      settings: const SoundSettings(channels: SoundChannels.passthrough),
      spdif: false,
    );
    expect(find.text('Surround to receiver'), findsNothing);
    expect(find.text('Uses the channels your speakers have.'), findsOneWidget);
  });

  testWidgets('outputs are listed, a missing one included', (tester) async {
    await pump(tester, PlayerSettingsPage.outputDevice);
    expect(find.widgetWithText(ScrollingText, _long), findsOneWidget);
    await tester.tap(find.text(_long));
    await tester.pumpAndSettle();
    expect(sound.device?.name, 'wasapi/spdif');
    native.devices(const [AudioDevice('wasapi/pc', 'Speakers')]);
    await tester.pumpAndSettle();
    expect(find.text('Not connected'), findsOneWidget);
    expect(find.text(_long), findsOneWidget);
    await tester.tap(find.text('Automatic'));
    await tester.pumpAndSettle();
    expect(find.text('Not connected'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
