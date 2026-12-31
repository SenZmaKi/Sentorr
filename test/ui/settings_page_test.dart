import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:sentorr/settings/models.dart';
import 'package:sentorr/settings/notifier.dart';
import 'package:sentorr/settings/picture_settings.dart';
import 'package:sentorr/settings/sound_settings.dart';
import 'package:sentorr/torrents/models.dart';
import 'package:sentorr/torrents/providers.dart';
import 'package:sentorr/ui/pages/settings/settings_category.dart';
import 'package:sentorr/ui/pages/settings/settings_group.dart';
import 'package:sentorr/ui/pages/settings/settings_nav.dart';
import 'package:sentorr/ui/components/interactive.dart';
import 'package:sentorr/ui/components/toggle.dart';
import 'package:sentorr/ui/pages/settings/settings_search.dart';
import 'package:torrent_stream/torrent_stream.dart' show TorrentProxyKind;

import '../support/library_entry.dart';
import '../support/settings_app.dart';

Finder _fieldOf(String tile) => find.descendant(
  of: find.ancestor(of: find.text(tile), matching: find.byType(SettingsTile)),
  matching: find.byType(TextField),
);

Finder _menuItem(String label) => find.descendant(
  of: find.byType(MenuItemButton),
  matching: find.text(label),
);

void main() {
  testWidgets('changing the download folder says what stays', (tester) async {
    final container = await pumpSettings(
      tester,
      const Size(1440, 1000),
      settings: const AppSettings(
        downloads: DownloadPreferences(directory: '/mine'),
      ),
      library: [
        for (final n in [1, 2]) entry(episode(number: n)),
      ],
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Downloads').first);
    await tester.pumpAndSettle();
    String? folder() => container.read(settingsProvider).downloads.directory;

    await tester.tap(find.text('Reset').first);
    await tester.pumpAndSettle();
    expect(find.textContaining('2 existing downloads stay'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(folder(), '/mine');

    await tester.tap(find.text('Reset').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Change folder'));
    await tester.pumpAndSettle();
    expect(folder(), isNull);
  });

  testWidgets('settings selection glides between rows across group headings', (
    tester,
  ) async {
    await pumpSettings(tester, const Size(1440, 1000));
    await tester.pumpAndSettle();
    final nav = find.byType(SettingsNav);
    final indicator = find.descendant(
      of: nav,
      matching: find.byType(AnimatedPositioned),
    );
    for (final label in ['Streaming', 'General', 'Playback']) {
      final start = tester.getTopLeft(indicator).dy;
      final text = find.descendant(of: nav, matching: find.text(label));
      final row = find
          .ancestor(of: text, matching: find.byType(Interactive))
          .first;
      final target = tester.getTopLeft(row).dy;
      await tester.tap(text);
      await tester.pump();
      expect(tester.getTopLeft(indicator).dy, closeTo(start, .01));
      await tester.pump(const Duration(milliseconds: 100));
      final middle = tester.getTopLeft(indicator).dy;
      expect(middle, greaterThan(math.min(start, target)));
      expect(middle, lessThan(math.max(start, target)));
      await tester.pumpAndSettle();
      expect(tester.getRect(indicator), tester.getRect(row));
    }
  });

  testWidgets('compact category opening animates', (tester) async {
    await pumpSettings(tester, const Size(390, 844));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Streaming'));
    await tester.pump();
    final back = find.text('All settings');
    final fade = find
        .ancestor(of: back, matching: find.byType(FadeTransition))
        .first;
    expect(tester.widget<FadeTransition>(fade).opacity.value, 0);
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.widget<FadeTransition>(fade).opacity.value, greaterThan(0));
    expect(tester.widget<FadeTransition>(fade).opacity.value, lessThan(1));
    await tester.pumpAndSettle();
    expect(tester.widget<FadeTransition>(fade).opacity.value, 1);
  });

  testWidgets('category content fades on first visit and when returning', (
    tester,
  ) async {
    await pumpSettings(tester, const Size(1440, 1000));
    await tester.pumpAndSettle();
    for (final label in ['Streaming', 'Finding torrents']) {
      await tester.tap(find.text(label).first);
      await tester.pump();
      final header = find.text(label).last;
      final opacity = find
          .ancestor(of: header, matching: find.byType(FadeTransition))
          .first;
      expect(tester.widget<FadeTransition>(opacity).opacity.value, lessThan(1));
      await tester.pump(const Duration(milliseconds: 100));
      expect(
        tester.widget<FadeTransition>(opacity).opacity.value,
        greaterThan(0),
      );
      expect(tester.widget<FadeTransition>(opacity).opacity.value, lessThan(1));
      await tester.pumpAndSettle();
      expect(tester.widget<FadeTransition>(opacity).opacity.value, 1);
    }
  });

  for (final (name, size) in [
    ('compact', const Size(390, 844)),
    ('desktop', const Size(1440, 1000)),
  ]) {
    testWidgets('every category lays out at $name width', (tester) async {
      await pumpSettings(tester, size);
      for (final category in SettingsCategory.available) {
        if (size.width < 840) {
          await tester.ensureVisible(find.text(category.title));
          await tester.pumpAndSettle();
          await tester.tap(find.text(category.title));
        } else {
          await tester.tap(find.text(category.title).first);
        }
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: category.title);
        if (size.width < 840) {
          await tester.tap(find.text('All settings'));
          await tester.pumpAndSettle();
        }
      }
    });
  }

  testWidgets('search shows matching settings from every category', (
    tester,
  ) async {
    await pumpSettings(tester, const Size(1440, 1000));
    await tester.enterText(find.byType(TextField).first, 'tray');
    await tester.pumpAndSettle();
    expect(find.text('Close to tray'), findsOneWidget);
    expect(find.text('Preferred quality'), findsNothing);
    await tester.enterText(find.byType(TextField).first, 'zzzz');
    await tester.pumpAndSettle();
    expect(find.textContaining('No settings match'), findsOneWidget);
  });

  testWidgets('a format gets its own decoder and returns to the default', (
    tester,
  ) async {
    final container = await pumpSettings(tester, const Size(1440, 1000));
    StreamingSettings streaming() => container.read(settingsProvider).streaming;
    await tester.enterText(find.byType(TextField).first, 'av1');
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.bySemanticsLabel('AV1 decoder: Use default'),
    );
    await tester.tap(find.bySemanticsLabel('AV1 decoder: Use default'));
    await tester.pumpAndSettle();
    await tester.tap(_menuItem('Software'));
    await tester.pumpAndSettle();
    await container.read(settingsProvider.notifier).flushed;
    expect(
      streaming().videoFormats[VideoFormat.av1],
      const VideoCompatibility(decoder: VideoDecoderMode.software),
    );
    expect(streaming().videoCompatibility, const VideoCompatibility());
    await tester.tap(find.bySemanticsLabel('AV1 decoder: Software'));
    await tester.pumpAndSettle();
    await tester.tap(_menuItem('Use default'));
    await tester.pumpAndSettle();
    await container.read(settingsProvider.notifier).flushed;
    expect(streaming().videoFormats.isEmpty, isTrue);
  }, variant: TargetPlatformVariant({TargetPlatform.android}));

  testWidgets('video compatibility choices are searchable and persist', (
    tester,
  ) async {
    final container = await pumpSettings(tester, const Size(1440, 1000));
    await tester.enterText(
      find.byType(TextField).first,
      'detect best configuration',
    );
    await tester.pumpAndSettle();
    expect(find.text('Detect best configuration'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'video compatibility');
    await tester.pumpAndSettle();
    await tester.tap(
      find.bySemanticsLabel('Video decoder: Auto (Hardware copy)'),
    );
    await tester.pumpAndSettle();
    await tester.tap(_menuItem('Software'));
    await tester.pumpAndSettle();
    await container.read(settingsProvider.notifier).flushed;
    expect(
      container.read(settingsProvider).streaming.videoCompatibility,
      const VideoCompatibility(decoder: VideoDecoderMode.software),
    );
    await tester.tap(find.bySemanticsLabel('Video renderer: Auto (GPU)'));
    await tester.pumpAndSettle();
    await tester.tap(_menuItem('Direct surface'));
    await tester.pumpAndSettle();
    await container.read(settingsProvider.notifier).flushed;
    expect(
      container.read(settingsProvider).streaming.videoCompatibility,
      const VideoCompatibility(
        decoder: VideoDecoderMode.hardware,
        renderer: VideoRendererMode.directSurface,
      ),
    );
    expect(find.bySemanticsLabel('Video decoder: Hardware'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Video decoder: Hardware'));
    await tester.pumpAndSettle();
    await tester.tap(_menuItem('Software'));
    await tester.pumpAndSettle();
    await container.read(settingsProvider.notifier).flushed;
    expect(
      container.read(settingsProvider).streaming.videoCompatibility,
      const VideoCompatibility(decoder: VideoDecoderMode.software),
    );
    expect(find.bySemanticsLabel('Video renderer: Auto (GPU)'), findsOneWidget);
  }, variant: TargetPlatformVariant({TargetPlatform.android}));

  testWidgets('player defaults are searchable and saved for the player', (
    tester,
  ) async {
    final container = await pumpSettings(tester, const Size(1440, 1000));
    await tester.pumpAndSettle();
    StreamingSettings saved() => container.read(settingsProvider).streaming;
    Finder controlOf(String tile, Type type) => find.descendant(
      of: find.ancestor(
        of: find.text(tile),
        matching: find.byType(SettingsTile),
      ),
      matching: find.byType(type),
    );
    Future<void> choose(String tile, String from, String to) async {
      await tester.enterText(find.byType(TextField).first, tile);
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.ancestor(
            of: find.text(tile).last,
            matching: find.byType(SettingsTile),
          ),
          matching: find.text(from),
        ),
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(_menuItem(to));
      await tester.pumpAndSettle();
      await tester.tap(_menuItem(to));
      await tester.pumpAndSettle();
    }

    await choose('Picture size', 'Fit', 'Fill');
    expect(saved().playback.picture.size, PictureSize.fill);
    await choose('Deinterlacing', 'Auto', 'On');
    expect(saved().playback.picture.deinterlacing, Deinterlacing.on);
    await choose('Playback speed', 'Normal', '1.25×');
    expect(saved().playback.speed, 1.25);
    await choose('Channels', 'Auto', 'Stereo');
    expect(saved().playback.sound.channels, SoundChannels.stereo);
    await choose('Subtitle size', '100%', '120%');
    expect(saved().subtitleStyle.scale, 120);
    await choose('Subtitle position', 'Bottom', '+10%');
    expect(saved().subtitleStyle.position, 90);
    await choose('Subtitle background', 'Box', 'Outline');
    expect(saved().subtitleStyle.background, SubtitleBackground.outline);

    await tester.enterText(find.byType(TextField).first, 'Night mode');
    await tester.pumpAndSettle();
    await tester.tap(controlOf('Night mode', SToggle).last);
    await tester.pumpAndSettle();
    expect(saved().playback.sound.nightMode, isTrue);
    expect(saved().playback.sound.channels, SoundChannels.stereo);
  });

  testWidgets('search forgives typos only when nothing matches as typed', (
    tester,
  ) async {
    await pumpSettings(tester, const Size(1440, 1000));
    await tester.enterText(find.byType(TextField).first, 'qualty');
    await tester.pumpAndSettle();
    expect(find.text('Preferred quality'), findsOneWidget);
    expect(find.textContaining('No settings match'), findsNothing);
    await tester.enterText(find.byType(TextField).first, 'seed');
    await tester.pumpAndSettle();
    expect(find.text('Share after downloading'), findsOneWidget);
    // "seed" is typed exactly, so "speed" settings stay out.
    expect(find.text('Download limit'), findsNothing);
  });

  testWidgets('a result names its category and opens it', (tester) async {
    await pumpSettings(tester, const Size(1440, 1000));
    await tester.enterText(find.byType(TextField).first, 'proxy');
    await tester.pumpAndSettle();
    expect(find.text('Proxy and VPN'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Open Network'));
    await tester.pumpAndSettle();
    expect(find.text('Speed'), findsOneWidget);
    expect(find.text('Proxy and VPN'), findsOneWidget);
  });

  group('SettingsSearch', () {
    bool match(String q, String terms, {bool fuzzy = false}) =>
        SettingsSearch(q, fuzzy: fuzzy).score(SettingsTerms(terms)) > 0;

    test('every query word starts a word, and none sits inside one', () {
      expect(match('pref qual', 'Preferred quality'), isTrue);
      expect(match('down', 'Simultaneous downloads'), isTrue);
      expect(match('ratio', 'Hardware acceleration'), isFalse);
      expect(match('port', 'Export to a file'), isFalse);
      expect(match('pref seed', 'Preferred quality'), isFalse);
      expect(match('', 'anything'), isTrue);
    });

    test('words written together match words written apart', () {
      expect(match('autodownload', 'Auto-download'), isTrue);
      expect(match('auto download', 'Autodownload'), isTrue);
      expect(match('wifi', 'Wait for Wi-Fi'), isTrue);
    });

    test('synonyms find each other', () {
      expect(match('seeding', 'Share after downloading'), isTrue);
      expect(match('directory', 'Torrent folder'), isTrue);
      expect(match('4k', 'Preferred quality'), isTrue);
    });

    test('plurals, "-ing" and filler words are seen through', () {
      expect(match('downloads', 'Download folder'), isTrue);
      expect(match('pairing', 'Pair a device'), isTrue);
      expect(match('turn off notifications', 'Allow notifications'), isTrue);
    });

    test('a row is found through what it sits under', () {
      int score(String q, String row) => SettingsSearch(q).score(
        SettingsTerms(row),
        group: const SettingsTerms('Speed'),
        category: 'Audio & network',
      );
      expect(score('network upload', 'Upload limit'), isPositive);
      expect(score('speed upload', 'Upload limit'), isPositive);
      expect(score('speed upload', 'Connections'), 0);
      // Half a category's name doesn't stand for everything in it.
      expect(score('audio', 'Connections'), 0);
      expect(score('audio network', 'Connections'), isPositive);
    });

    test('titles count for more than keywords, and those than subtitles', () {
      int score(SettingsTerms row) => SettingsSearch('speed').score(row);
      final title = score(const SettingsTerms('Playback speed'));
      final keyword = score(const SettingsTerms('Limit', keywords: 'speed'));
      final subtitle = score(const SettingsTerms('Limit', subtitle: 'A speed'));
      expect(title, greaterThan(keyword));
      expect(keyword, greaterThan(subtitle));
      expect(subtitle, isPositive);
    });

    test('typos are forgiven only when fuzzy', () {
      expect(match('notifcations', 'Allow notifications'), isFalse);
      expect(match('notifcations', 'Allow notifications', fuzzy: true), isTrue);
      expect(match('seders', 'Minimum seeders', fuzzy: true), isTrue);
      expect(match('tray', 'Preferred quality', fuzzy: true), isFalse);
    });
  });

  testWidgets('a disabled source is left out of torrent searches', (
    tester,
  ) async {
    final container = await pumpSettings(tester, const Size(1440, 1000));
    await tester.tap(find.text('Finding torrents').first);
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Search YTS'));
    await tester.pumpAndSettle();
    await container.read(settingsProvider.notifier).flushed;
    expect(
      container.read(settingsProvider).sources.enabled(TorrentSourceId.yts),
      isFalse,
    );
    final ids = container
        .read(torrentResolverProvider)
        .repository
        .sources
        .map((s) => s.id);
    expect(ids, isNot(contains(TorrentSourceId.yts)));
    expect(ids, contains(TorrentSourceId.pirateBay));
  });

  testWidgets('a limit switches between a named value and a custom one', (
    tester,
  ) async {
    final container = await pumpSettings(tester, const Size(1440, 1000));
    int limit() =>
        container.read(settingsProvider).network.downloadLimitBytesPerSecond;
    expect(limit(), 0);
    await tester.tap(find.text('Network').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Unlimited').first);
    await tester.pumpAndSettle();
    await tester.tap(_menuItem('Custom'));
    await tester.pumpAndSettle();
    await container.read(settingsProvider.notifier).flushed;
    expect(limit(), 0, reason: 'nothing changes before a number is entered');
    expect(find.text('KB/s'), findsOneWidget);
    await tester.enterText(
      find.ancestor(
        of: find.textContaining('e.g.'),
        matching: find.byType(TextField),
      ),
      '500',
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    await container.read(settingsProvider.notifier).flushed;
    expect(limit(), 500 * 1024);
    await tester.tap(find.text('Custom').first);
    await tester.pumpAndSettle();
    await tester.tap(_menuItem('Unlimited'));
    await tester.pumpAndSettle();
    await container.read(settingsProvider.notifier).flushed;
    expect(limit(), 0);
    expect(find.text('KB/s'), findsNothing);
  });

  testWidgets('choosing a proxy shows where it is and how to log in', (
    tester,
  ) async {
    final container = await pumpSettings(tester, const Size(1440, 1000));
    await tester.tap(find.text('Network').first);
    await tester.pumpAndSettle();
    expect(find.text('Proxy and VPN'), findsOneWidget);
    expect(find.text('Proxy host'), findsNothing);
    await tester.ensureVisible(find.text('None').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('None').first);
    await tester.pumpAndSettle();
    await tester.tap(_menuItem('SOCKS5'));
    await tester.pumpAndSettle();
    NetworkSettings network() => container.read(settingsProvider).network;
    expect(find.text('Proxy password'), findsOneWidget);
    // Torrents keep their route until the whole proxy is entered.
    await tester.enterText(_fieldOf('Proxy host'), 'proxy.example');
    await tester.pumpAndSettle();
    await container.read(settingsProvider.notifier).flushed;
    expect(network().proxy.kind, TorrentProxyKind.none);
    await tester.ensureVisible(find.text('Apply'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Apply'));
    await tester.pumpAndSettle();
    await container.read(settingsProvider.notifier).flushed;
    expect(network().proxy.kind, TorrentProxyKind.socks5);
    expect(network().proxy.host, 'proxy.example');
  });

  testWidgets('resizing keeps the category that was open', (tester) async {
    await pumpSettings(tester, const Size(1440, 1000));
    await tester.tap(find.text('Network').first);
    await tester.pumpAndSettle();
    tester.view.physicalSize = const Size(420, 900);
    await tester.pumpAndSettle();
    expect(find.text('All settings'), findsOneWidget);
    expect(find.text('Proxy and VPN'), findsOneWidget);
  });

  testWidgets('back from a search result returns to the results', (
    tester,
  ) async {
    await pumpSettings(tester, const Size(420, 900));
    await tester.enterText(find.byType(TextField).first, 'proxy');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Network').first);
    await tester.pumpAndSettle();
    expect(find.text('Search results'), findsOneWidget);
    await tester.tap(find.text('Search results'));
    await tester.pumpAndSettle();
    expect(find.text('Search results'), findsNothing);
    expect(find.text('Proxy and VPN'), findsOneWidget);
    expect(find.text('proxy'), findsOneWidget);
  });
}
