import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/ui/pages/settings/settings_category.dart';
import 'package:sentorr/ui/pages/settings/settings_group.dart';

import '../support/settings_app.dart';

/// What people type, and a setting that has to be among the first groups
/// found. Add a line for each new setting.
const _searches = {
  // Watching
  'playback speed': 'Playback speed',
  'speed': 'Playback speed',
  'resume': 'Resume rewind',
  'pip': 'Pause when leaving the app',
  'autoplay': 'Play next episode automatically',
  'next episode': 'Play next episode automatically',
  'skip intro': 'Skip intros automatically',
  'crop': 'Picture size',
  'black bars': 'Picture size',
  'gpu': 'Video decoder',
  'hardware acceleration': 'Video decoder',
  'hevc': 'Per format',
  'black screen': 'Video decoder',
  'surround': 'Channels',
  '5.1': 'Channels',
  'subtitle color': 'Subtitle background',
  'subtitle font': 'Subtitle size',
  'subtitles language': 'Preferred subtitle language',
  'captions': 'Enable captions by default',
  'dub': 'Preferred audio language',
  // Torrents
  '4k': 'Preferred quality',
  'language': 'Release languages',
  'ask before playing': 'Show before playing',
  'yts': 'YTS',
  'stutter': 'Download ahead',
  'lag': 'Download ahead',
  'timeout': 'Connection timeout',
  'download location': 'Download folder',
  'storage location': 'Download folder',
  'keep episodes': 'Episodes kept per series',
  'offline': 'Smart downloads',
  'download speed': 'Download limit',
  'bandwidth': 'Download limit',
  'data usage': 'Download limit',
  'seeding': 'Share after downloading',
  'stop seeding': 'Share after downloading',
  'seed ratio': 'Share at least',
  'vpn': 'VPN interface',
  'kill switch': 'VPN interface',
  'proxy password': 'Proxy',
  'port': 'Open a port on the router',
  'dht': 'Find peers without a tracker (DHT)',
  // App
  'dark mode': 'Theme',
  'start with windows': 'Launch at startup',
  'close button': 'Close to tray',
  'tray': 'Close to tray',
  'reset': 'Reset settings',
  'turn off notifications': 'Allow notifications',
  'episode alerts': 'New episodes',
  'phone': 'Pair a device',
  'watch history': 'Export to a file',
  'restore': 'Import from a file',
  'free up space': 'Space for downloads',
  'disk usage': 'Space for downloads',
  'limit': 'Space for downloads',
  'clear cache': 'Clear image cache',
  'posters': 'Clear image cache',
  'metadata': 'Catalog pages',
  'version': 'Sentorr ',
  'changelog': 'Sentorr ',
  'donate': 'GitHub Sponsors',
  'bug': 'Star Sentorr on GitHub',
};

List<String> _titles(WidgetTester tester) => [
  for (final tile in tester.widgetList<SettingsTile>(find.byType(SettingsTile)))
    tile.title,
];

void main() {
  testWidgets('common searches find their setting', (tester) async {
    await pumpSettings(tester, const Size(1440, 1000));
    for (final MapEntry(key: query, value: title) in _searches.entries) {
      await tester.enterText(find.byType(TextField).first, query);
      await tester.pumpAndSettle();
      expect(_titles(tester), contains(title), reason: query);
    }
  });

  testWidgets('every setting is found by its own name', (tester) async {
    await pumpSettings(tester, const Size(1440, 1000));
    final all = <String>{};
    for (final category in SettingsCategory.available) {
      await tester.tap(find.text(category.title).first);
      await tester.pumpAndSettle();
      all.addAll(_titles(tester));
    }
    expect(all.length, greaterThan(60));
    for (final title in all) {
      // The intro sources are found together, as one list.
      final query = title.replaceFirst(RegExp(r'^\d\. '), '');
      await tester.enterText(find.byType(TextField).first, query);
      await tester.pumpAndSettle();
      expect(_titles(tester), contains(title), reason: query);
    }
  });

  testWidgets('the best match comes first', (tester) async {
    await pumpSettings(tester, const Size(1440, 1000));
    for (final (query, first) in [
      ('playback speed', 'Playback speed'),
      ('download folder', 'Download folder'),
      ('theme', 'Theme'),
      ('seeding', 'Share after downloading'),
      ('streaming', 'Download ahead'),
      ('network', 'Download limit'),
      ('audio', 'Preferred audio language'),
    ]) {
      await tester.enterText(find.byType(TextField).first, query);
      await tester.pumpAndSettle();
      expect(_titles(tester).first, first, reason: query);
    }
  });

  testWidgets('a search finds nothing rather than something unrelated', (
    tester,
  ) async {
    await pumpSettings(tester, const Size(1440, 1000));
    for (final query in ['1337x', 'skip recap', 'logs', 'zzzz']) {
      await tester.enterText(find.byType(TextField).first, query);
      await tester.pumpAndSettle();
      expect(_titles(tester), isEmpty, reason: query);
    }
  });
}
