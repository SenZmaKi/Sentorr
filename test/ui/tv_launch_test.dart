import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/app/services.dart';
import 'package:sentorr/downloads/manager.dart';
import 'package:sentorr/library/playback.dart';
import 'package:sentorr/player/launch.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/player/preparation.dart';
import 'package:sentorr/player/queue_builder.dart';
import 'package:sentorr/player/session.dart';
import 'package:sentorr/player/stream/offline_source.dart';
import 'package:sentorr/player/stream/prepared_stream.dart';
import 'package:sentorr/settings/models.dart';
import 'package:sentorr/torrents/models.dart';
import 'package:sentorr/torrents/providers.dart';
import 'package:sentorr/torrents/repository.dart';
import 'package:sentorr/torrents/resolution_models.dart';
import 'package:sentorr/ui/components/buttons.dart';
import 'package:sentorr/ui/components/remote/remote.dart';
import 'package:sentorr/ui/pages/launch/launch_dialog.dart';
import 'package:sentorr/ui/pages/launch/launch_host.dart';

import '../support/fake_following.dart';
import '../support/fake_history.dart';
import '../support/fake_imdb.dart';
import '../support/fake_library.dart';
import '../support/fake_lists.dart';
import '../support/fake_paths.dart';
import '../support/fake_sync.dart';
import '../support/fake_torrents.dart';
import '../support/tv.dart';

class _NoPreparation extends PreparedStreams {
  _NoPreparation() : super(create: (_, _) => throw StateError('Unused'));

  @override
  void start(
    PlaybackItem item,
    TorrentCandidate candidate, {
    Duration lifetime = const Duration(minutes: 1),
  }) {}
}

/// Presses Play on a page, which opens the launch dialog.
Future<ProviderContainer> _play(
  WidgetTester tester,
  Future<List<TorrentRelease>> Function(TorrentQuery) answer, {
  String? peer,
  bool series = false,
}) async {
  await loadTvFonts();
  final container = ProviderContainer(
    overrides: [
      initialSettingsProvider.overrideWithValue(const AppSettings()),
      preparedStreamsProvider.overrideWithValue(_NoPreparation()),
      ...watchListsOverrides(),
      ...syncOverrides(),
      ...followedSeriesOverrides(),
      ...libraryOverrides([]),
      downloadsProvider.overrideWith((ref) => Stream.value(const [])),
      appPathsProvider.overrideWithValue(
        (await tester.runAsync(temporaryAppPaths))!,
      ),
      if (peer != null)
        peerSourceProvider.overrideWithValue(
          (_) => PeerFile(Uri.parse('http://127.0.0.1:1/media'), peer),
        ),
      ...watchHistoryOverrides(),
      imdbRepositoryProvider.overrideWithValue(FakeImdbRepository()),
      torrentRepositoryProvider.overrideWithValue(
        TorrentRepository([FakeTorrentSource(answer)]),
      ),
    ],
  );
  addTearDown(container.dispose);
  await pumpTv(
    tester,
    LaunchHost(
      child: Center(
        child: InitialFocus(
          child: SButton(
            label: 'Watch',
            onPressed: () => container
                .read(playbackLaunchProvider.notifier)
                .start(PlayTitle(fakeTitle(1, series: series))),
          ),
        ),
      ),
    ),
    container: container,
  );
  await press(tester, Remote.select);
  return container;
}

final _several = [
  fakeRelease(1, name: 'Title 1 2026 1080p'),
  fakeRelease(2, name: 'Title 1 2026 720p', resolution: 720),
  fakeRelease(3, name: 'Title 1 2026 480p', resolution: 480),
];
final _delay = const TorrentSettings().autoActionDelay;

void main() {
  testWidgets('starts on Play, and a direction stops the countdown', (
    tester,
  ) async {
    final container = await _play(tester, (_) async => _several);
    expect(find.textContaining('Play in'), findsOneWidget);
    expect(focusedLabel(), startsWith('Play in'));
    await press(tester, Remote.up);
    expect(focusedLabel(), 'Show 2 more');
    await tester.pump(_delay * 2);
    expect(container.read(playerSessionProvider), isNull);
    expect(find.text('Play'), findsOneWidget);
    await expectRemoteReachesAll(tester);
    await tester.binding.handlePopRoute();
    await settleTv(tester);
    expect(container.read(playbackLaunchProvider), isNull);
    expect(focusedLabel(), 'Watch');
  });

  testWidgets('Select plays at once during the countdown', (tester) async {
    final container = await _play(tester, (_) async => _several);
    await press(tester, Remote.select);
    expect(find.byType(LaunchDialog), findsNothing);
    expect(container.read(playerSessionProvider), isNotNull);
  });

  testWidgets('focus passes from Cancel to Play as the torrent is found', (
    tester,
  ) async {
    final answer = Completer<List<TorrentRelease>>();
    await _play(tester, (_) => answer.future);
    expect(focusedLabel(), 'Cancel');
    answer.complete(_several);
    await settleTv(tester);
    expect(focusedLabel(), startsWith('Play in'));
  });

  testWidgets('choosing another torrent goes on to Play', (tester) async {
    final container = await _play(tester, (_) async => _several);
    await press(tester, Remote.up);
    await press(tester, Remote.select);
    final best = focusedLabel();
    expect(best, contains('1080'));
    expectFocusVisible();
    await press(tester, Remote.down);
    expect(focusedLabel(), contains('720'));
    await press(tester, Remote.select);
    expect(focusedLabel(), 'Play');
    // Up goes back to it.
    await press(tester, Remote.up);
    expect(focusedLabel(), contains('720'));
    await press(tester, Remote.select, times: 2);
    expect(
      container
          .read(playerSessionProvider)!
          .torrents['tt1']!
          .release
          .resolution,
      720,
    );
  });

  testWidgets('filters are in reach, and clearing them loses nothing', (
    tester,
  ) async {
    final container = await _play(tester, (_) async => _several);
    await press(tester, Remote.up);
    await press(tester, Remote.select);
    await press(tester, Remote.up);
    expectFocusVisible();
    for (var i = 0; focusedLabel() != 'Filters' && i < 3; i++) {
      await press(tester, Remote.right);
    }
    await press(tester, Remote.select);
    expect(focusedLabel(), 'Filters');
    await expectRemoteReachesAll(tester);
    container
        .read(torrentFiltersProvider.notifier)
        .set(
          container
              .read(torrentFiltersProvider)
              .copyWith(nameContains: 'nothing has this'),
        );
    await settleTv(tester);
    expectFocusVisible();
    for (var i = 0; focusedLabel() != 'Clear filters' && i < 12; i++) {
      await press(tester, Remote.down);
    }
    await press(tester, Remote.select);
    expectFocusVisible();
    expect(focusedLabel(), startsWith('Title 1'));
  });

  testWidgets('a copy elsewhere starts on Play, then streams instead', (
    tester,
  ) async {
    await _play(tester, (_) async => _several, peer: 'Laptop');
    expect(find.text('Play from Laptop?'), findsOneWidget);
    expect(focusedLabel(), startsWith('Play in'));
    await press(tester, Remote.left);
    expect(focusedLabel(), 'Stream instead');
    await press(tester, Remote.select);
    expect(focusedLabel(), startsWith('Play in'));
  });

  testWidgets('a miss starts on the title to search under', (tester) async {
    final container = await _play(tester, (_) async => []);
    expect(find.text('Couldn’t find a torrent'), findsOneWidget);
    expect(focusedLabel(), 'Title to search for');
    await expectRemoteReachesAll(tester);
    await press(tester, Remote.down);
    expect(focusedLabel(), anyOf('Search', 'Cancel'));
    await tester.binding.handlePopRoute();
    await settleTv(tester);
    expect(container.read(playbackLaunchProvider), isNull);
  });

  testWidgets('a failure starts on Try again', (tester) async {
    final container = await _play(
      tester,
      (_) async => [],
      // Its seasons are not to be had.
      series: true,
    );
    expect(container.read(playbackLaunchProvider)!.error, isNotNull);
    expect(focusedLabel(), 'Try again');
    await expectRemoteReachesAll(tester);
  });
}
