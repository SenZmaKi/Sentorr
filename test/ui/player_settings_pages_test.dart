import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/player/engine.dart';
import 'package:sentorr/player/playback_controls.dart';
import 'package:sentorr/settings/models.dart';
import 'package:sentorr/app/services.dart';
import 'package:sentorr/ui/pages/player/panel_slot.dart';
import 'package:sentorr/ui/pages/player/player_dock.dart';
import 'package:sentorr/ui/pages/player/player_actions.dart';
import 'package:sentorr/ui/pages/player/player_layout.dart';
import 'package:sentorr/ui/pages/player/player_ui.dart';
import 'package:sentorr/ui/pages/player/settings_menu.dart';
import 'package:sentorr/ui/shared/player_view.dart';
import 'package:sentorr/ui/shared/theme/theme.dart';

import '../support/tv.dart' show loadTvFonts;
import '../support/viewports.dart';
import 'player_tv_support.dart' show TvEngine;

/// Every settings page at every window size and input, at ordinary and large
/// text. A new page is covered by being in [PlayerSettingsPage].
void main() {
  setUpAll(loadTvFonts);

  for (final (name, scale) in [
    ('phone portrait', 1.5),
    ('phone landscape small', 1.5),
    ('desktop', 1.0),
  ]) {
    {
      final viewport = viewports.firstWhere((v) => v.name == name);
      testWidgets('settings pages fit a ${viewport.name} at text ×$scale', (
        tester,
      ) async {
        useViewport(tester, viewport);
        final open = await _pump(tester, viewport, scale: scale, moved: true);
        for (final page in PlayerSettingsPage.values) {
          open.ui.openSettings(page);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: page.name);
          final menu = tester.getRect(find.byType(SettingsMenu));
          expect(
            (Offset.zero & viewport.size).contains(menu.topLeft),
            isTrue,
            reason: page.name,
          );
          expect(menu.bottom, lessThanOrEqualTo(viewport.size.height));
          expect(menu.right, lessThanOrEqualTo(viewport.size.width));
        }
        await open.close();
      });
    }
  }

  testWidgets('a phone on its side gives settings its height', (tester) async {
    final viewport = viewports.firstWhere((v) => v.name == 'phone landscape');
    useViewport(tester, viewport);
    final open = await _pump(tester, viewport);
    final menu = tester.getRect(find.byType(SettingsMenu));
    expect(menu.height, greaterThan(viewport.size.height * 0.9));
    expect(menu.width, lessThanOrEqualTo(viewport.size.width * 2 / 3));
    await open.close();
  });

  testWidgets('an upright phone gets a sheet as tall as its rows', (
    tester,
  ) async {
    final viewport = viewports.first;
    useViewport(tester, viewport);
    final open = await _pump(tester, viewport);
    final menu = tester.getRect(find.byType(SettingsMenu));
    expect(menu.width, viewport.size.width - 16);
    expect(menu.bottom, viewport.size.height - 8);
    expect(menu.height, lessThan(viewport.size.height * 0.75));
    await open.close();
  });

  test('Back climbs pages one at a time', () {
    final ui = PlayerUi()..openSettings(PlayerSettingsPage.volume);
    expect(ui.settingsBack(), isTrue);
    expect(ui.settingsPage, PlayerSettingsPage.audio);
    expect(ui.settingsBack(), isTrue);
    expect(ui.settingsPage, PlayerSettingsPage.root);
    expect(ui.settingsBack(), isFalse);
    ui.dispose();
  });
}

typedef _Open = ({PlayerUi ui, Future<void> Function() close});

/// Settings at [viewport], to be closed before the test's timers are checked.
Future<_Open> _pump(
  WidgetTester tester,
  TestViewport viewport, {
  double scale = 1,
  bool moved = false,
}) async {
  final engine = TvEngine();
  // Settings away from their defaults, which show the most.
  if (moved) {
    engine.playback.state = engine.playback.state.copyWith(rate: 1.05);
    await engine.delay.setAudio(const Duration(seconds: -60));
    await engine.delay.setSubtitles(const Duration(seconds: 60));
  }
  final ui = PlayerUi()..toggle(PlayerPanel.settings);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        initialSettingsProvider.overrideWithValue(const AppSettings()),
        playbackEngineProvider.overrideWithValue(engine),
      ],
      child: MaterialApp(
        theme: buildSentorrTheme(Brightness.dark, input: viewport.input),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: withInput(viewport, child!),
        ),
        home: Scaffold(
          body: Consumer(
            builder: (context, ref, _) {
              final actions = PlayerActions(
                controls: ref.read(playbackControlsProvider),
                ui: ui,
                view: ref.read(playerViewProvider.notifier),
              );
              return PlayerLayoutScope(
                child: ListenableBuilder(
                  listenable: ui,
                  builder: (context, _) {
                    final popup = context.playerLayout.settingsPopup(ui);
                    final panel = (
                      width: PlayerMetrics.menuWidth,
                      child: SettingsMenu(
                        key: const ValueKey('settings'),
                        actions: actions,
                      ),
                    );
                    return PlayerDock(
                      panel: popup ? null : panel,
                      child: Stack(
                        children: [
                          PanelSlot(clearance: 96, popup: popup, panel: panel),
                        ],
                      ),
                    );
                  },
                ),
              );
            },
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return (
    ui: ui,
    close: () async {
      await tester.pumpWidget(const SizedBox());
      ui.dispose();
      engine.delay.dispose();
      engine.sound.dispose();
      engine.streaming.dispose();
      await tester.pump(const Duration(minutes: 1));
    },
  );
}
