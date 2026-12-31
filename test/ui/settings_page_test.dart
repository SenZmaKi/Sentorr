import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/library/models.dart';
import 'package:sentorr/library/notifier.dart';

import 'package:sentorr/app/services.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/player/stream/session_config.dart';
import 'package:sentorr/settings/models.dart';
import 'package:sentorr/settings/notifier.dart';
import 'package:sentorr/settings/picture_settings.dart';
import 'package:sentorr/settings/repository.dart';
import 'package:sentorr/settings/sound_settings.dart';
import 'package:sentorr/shared/net/net.dart';
import 'package:sentorr/shared/persistence/json_file_store.dart';
import 'package:sentorr/torrents/models.dart';
import 'package:sentorr/torrents/providers.dart';
import 'package:sentorr/torrents/repository.dart';
import 'package:sentorr/ui/pages/settings/settings_category.dart';
import 'package:sentorr/ui/pages/settings/settings_group.dart';
import 'package:sentorr/ui/pages/settings/settings_page.dart';
import 'package:sentorr/ui/pages/settings/settings_nav.dart';
import 'package:sentorr/ui/components/interactive.dart';
import 'package:sentorr/ui/components/toggle.dart';
import 'package:sentorr/ui/pages/settings/settings_search.dart';
import 'package:sentorr/ui/shared/theme/theme.dart';
import 'package:sentorr/watching/models.dart';
import 'package:torrent_stream/torrent_stream.dart' show TorrentProxyKind;

import '../support/fake_following.dart';
import '../support/fake_lists.dart';
import '../support/fake_library.dart';
import '../support/fake_sync.dart';
import '../support/fake_history.dart';
import '../support/fake_imdb.dart';
import '../support/fake_torrents.dart';
import '../support/library_entry.dart';

Finder _fieldOf(String tile) => find.descendant(
  of: find.ancestor(of: find.text(tile), matching: find.byType(SettingsTile)),
  matching: find.byType(TextField),
);

class _Source extends FakeTorrentSource {
  _Source(this.id) : super((_) async => []);
  @override
  final TorrentSourceId id;
}

/// Saves in memory: real file IO never completes in a widget test.
class _MemorySettings extends SettingsRepository {
  _MemorySettings() : super(JsonFileStore(File('unused')));

  @override
  Future<void> save(AppSettings settings) async {}
}

Future<ProviderContainer> _pump(
  WidgetTester tester,
  Size size, {
  AppSettings settings = const AppSettings(),
  List<LibraryEntry> library = const [],
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final network = NetworkClient(http2: false, logging: false);
  addTearDown(network.close);
  final container = ProviderContainer(
    overrides: [
      networkClientProvider.overrideWithValue(network),
      initialSettingsProvider.overrideWithValue(settings),
      settingsRepositoryProvider.overrideWithValue(_MemorySettings()),
      torrentDirectoryProvider.overrideWithValue('/torrents'),
      downloadsDirectoryProvider.overrideWithValue('/downloads'),
      ...watchListsOverrides(),
      ...followedSeriesOverrides(),
      ...syncOverrides(),
      ...libraryOverrides(library),
      ...watchHistoryOverrides([
        WatchEntry.of(
          PlaybackItem(title: fakeTitle(1)),
          position: const Duration(minutes: 30),
          duration: const Duration(hours: 1),
        ),
      ]),
      torrentRepositoryProvider.overrideWithValue(
        TorrentRepository([
          for (final id in TorrentSourceId.values) _Source(id),
        ]),
      ),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: buildSentorrTheme(Brightness.dark),
        home: const Scaffold(body: SettingsPage()),
      ),
    ),
  );
  return container;
}

Finder _menuItem(String label) => find.descendant(
  of: find.byType(MenuItemButton),
  matching: find.text(label),
);

void main() {
  testWidgets('changing the download folder says what stays', (tester) async {
    final container = await _pump(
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
    await _pump(tester, const Size(1440, 1000));
    await tester.pumpAndSettle();
    final nav = find.byType(SettingsNav);
    final indicator = find.descendant(
      of: nav,
      matching: find.byType(AnimatedPositioned),
    );
    for (final label in ['Streaming', 'General', 'Finding torrents']) {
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
    await _pump(tester, const Size(390, 844));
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
    await _pump(tester, const Size(1440, 1000));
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
      await _pump(tester, size);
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
    await _pump(tester, const Size(1440, 1000));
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
    final container = await _pump(tester, const Size(1440, 1000));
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
    final container = await _pump(tester, const Size(1440, 1000));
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
    final container = await _pump(tester, const Size(1440, 1000));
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
    await _pump(tester, const Size(1440, 1000));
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
    await _pump(tester, const Size(1440, 1000));
    await tester.enterText(find.byType(TextField).first, 'proxy');
    await tester.pumpAndSettle();
    expect(find.text('Proxy and VPN'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Open Network'));
    await tester.pumpAndSettle();
    expect(find.text('Speed'), findsOneWidget);
    expect(find.text('Proxy and VPN'), findsOneWidget);
  });

  group('settingsMatch', () {
    bool match(String q, String terms, {bool fuzzy = false}) =>
        settingsMatch(q, [terms], fuzzy: fuzzy);

    test('every query word starts or sits inside a word', () {
      expect(match('pref qual', 'Preferred quality'), isTrue);
      expect(match('load', 'Simultaneous downloads'), isTrue);
      expect(match('pref seed', 'Preferred quality'), isFalse);
      expect(match('', 'anything'), isTrue);
    });

    test('words written together match words written apart', () {
      expect(match('autodownload', 'Auto-download'), isTrue);
      expect(match('auto download', 'Autodownload'), isTrue);
    });

    test('synonyms find each other', () {
      expect(match('seeding', 'Share after downloading'), isTrue);
      expect(match('directory', 'Torrent folder'), isTrue);
      expect(match('4k', 'Preferred quality'), isTrue);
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
    final container = await _pump(tester, const Size(1440, 1000));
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
    final container = await _pump(tester, const Size(1440, 1000));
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
    final container = await _pump(tester, const Size(1440, 1000));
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
    await _pump(tester, const Size(1440, 1000));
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
    await _pump(tester, const Size(420, 900));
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
