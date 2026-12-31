import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/library/models.dart';
import 'package:sentorr/library/notifier.dart';

import 'package:sentorr/app/services.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/player/stream/session_config.dart';
import 'package:sentorr/settings/models.dart';
import 'package:sentorr/settings/repository.dart';
import 'package:sentorr/shared/net/net.dart';
import 'package:sentorr/shared/persistence/json_file_store.dart';
import 'package:sentorr/torrents/models.dart';
import 'package:sentorr/torrents/providers.dart';
import 'package:sentorr/torrents/repository.dart';
import 'package:sentorr/ui/pages/settings/settings_page.dart';
import 'package:sentorr/ui/shared/theme/theme.dart';
import 'package:sentorr/watching/models.dart';

import 'fake_following.dart';
import 'fake_lists.dart';
import 'fake_library.dart';
import 'fake_sync.dart';
import 'fake_history.dart';
import 'fake_imdb.dart';
import 'fake_torrents.dart';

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

/// The settings page on a screen of [size], saving in memory.
Future<ProviderContainer> pumpSettings(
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
