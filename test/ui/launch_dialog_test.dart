import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/app/services.dart';
import 'package:sentorr/downloads/manager.dart';
import 'package:sentorr/downloads/models.dart';
import 'package:sentorr/imdb/models.dart';
import 'package:sentorr/library/models.dart';
import 'package:sentorr/library/playback.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/player/launch.dart';
import 'package:sentorr/player/preparation.dart';
import 'package:sentorr/player/queue_builder.dart';
import 'package:sentorr/player/session.dart';
import 'package:sentorr/player/stream/prepared_stream.dart';
import 'package:sentorr/player/stream/offline_source.dart';
import 'package:sentorr/settings/models.dart';
import 'package:sentorr/torrents/filters.dart';
import 'package:sentorr/torrents/models.dart';
import 'package:sentorr/torrents/resolution_models.dart';
import 'package:sentorr/torrents/providers.dart';
import 'package:sentorr/torrents/repository.dart';
import 'package:sentorr/ui/components/cards/title_preview.dart';
import 'package:sentorr/ui/pages/launch/launch_dialog.dart';
import 'package:sentorr/ui/pages/launch/launch_host.dart';
import 'package:sentorr/ui/pages/torrent_picker/torrent_option.dart';
import 'package:sentorr/ui/shared/early_search.dart';
import 'package:sentorr/ui/shared/play_route.dart';
import 'package:sentorr/ui/shared/theme/theme.dart';

import '../support/fake_following.dart';
import '../support/fake_lists.dart';
import '../support/fake_library.dart';
import '../support/fake_history.dart';
import '../support/fake_imdb.dart';
import '../support/fake_sync.dart';
import '../support/fake_torrents.dart';
import '../support/fake_paths.dart';

final _autoActionDelay = const TorrentSettings().autoActionDelay;

// These tests exercise launch selection, without mounting a player to take
// ownership of the speculative stream. Preparation has its own tests.
class _NoPreparation extends PreparedStreams {
  _NoPreparation() : super(create: (_, _) => throw StateError('Unused'));

  @override
  void start(
    PlaybackItem item,
    TorrentCandidate candidate, {
    Duration lifetime = const Duration(minutes: 1),
  }) {}
}

Future<ProviderContainer> _pump(
  WidgetTester tester,
  Future<List<TorrentRelease>> Function(TorrentQuery) answer, {
  List<LibraryEntry> library = const [],
  List<DownloadItem> downloads = const [],
  String? peer,
  bool buffered = false,
  AppSettings settings = const AppSettings(),
  bool early = false,
}) async {
  tester.view.physicalSize = const Size(1280, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final container = ProviderContainer(
    overrides: [
      initialSettingsProvider.overrideWithValue(settings),
      preparedStreamsProvider.overrideWithValue(_NoPreparation()),
      ...watchListsOverrides(),
      ...syncOverrides(),
      ...followedSeriesOverrides(),
      ...libraryOverrides(library),
      downloadsProvider.overrideWith((ref) => Stream.value(downloads)),
      appPathsProvider.overrideWithValue(
        (await tester.runAsync(temporaryAppPaths))!,
      ),
      if (peer != null)
        peerSourceProvider.overrideWithValue(
          (_) => PeerFile(
            Uri.parse('http://127.0.0.1:1/media'),
            peer,
            buffered: buffered,
          ),
        ),
      ...watchHistoryOverrides(),
      imdbRepositoryProvider.overrideWithValue(FakeImdbRepository()),
      torrentRepositoryProvider.overrideWithValue(
        TorrentRepository([FakeTorrentSource(answer)]),
      ),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: buildSentorrTheme(Brightness.dark),
        home: LaunchHost(
          child: Scaffold(
            body: Consumer(
              builder: (context, ref, _) => TextButton(
                onPressed: () => early
                    ? ref.searchTitleAnyway(
                        fakeTitle(1),
                        released: const ImdbDate(year: 2999, month: 3, day: 14),
                      )
                    : ref.playTitle(fakeTitle(1)),
                child: const Text('Play title'),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Play title'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  return container;
}

void main() {
  testWidgets('a season pack keeps its notice and plays after the countdown', (
    tester,
  ) async {
    final container = await _pump(
      tester,
      (_) async => [fakeRelease(1, pack: true)],
    );
    expect(
      find.text(
        'This is a whole season; the episode is picked from its files.',
      ),
      findsOneWidget,
    );
    expect(find.text('Play in 4s'), findsOneWidget);
    expect(container.read(playerSessionProvider), isNull);

    await tester.pump(_autoActionDelay);
    await tester.pumpAndSettle();
    expect(find.byType(LaunchDialog), findsNothing);
    expect(container.read(playerSessionProvider)!.torrents, contains('tt1'));
  });

  testWidgets('an exact match plays when the countdown ends', (tester) async {
    final container = await _pump(tester, (_) async => [fakeRelease(1)]);
    expect(find.text('Ready to play'), findsOneWidget);
    expect(find.text('Play in 4s'), findsOneWidget);
    expect(container.read(playerSessionProvider), isNull);

    await tester.pump(_autoActionDelay);
    await tester.pumpAndSettle();
    expect(find.byType(LaunchDialog), findsNothing);
    expect(container.read(playerSessionProvider)!.torrents, contains('tt1'));
  });

  for (final peer in [null, 'Laptop']) {
    testWidgets(
      'without a countdown ${peer == null ? 'an exact match' : 'a copy'} '
      'waits for Play',
      (tester) async {
        final container = await _pump(
          tester,
          (_) async => [fakeRelease(1)],
          peer: peer,
          settings: const AppSettings(
            torrents: TorrentSettings(countDownToPlay: false),
          ),
        );
        await tester.pump(_autoActionDelay * 2);
        if (peer != null) {
          expect(find.text('Play from Laptop?'), findsOneWidget);
          await tester.tap(find.text('Stream instead'));
          await tester.pump();
          await tester.pump(_autoActionDelay * 2);
        }
        expect(find.text('Ready to play'), findsOneWidget);
        expect(container.read(playerSessionProvider), isNull);

        await tester.tap(find.text('Play'));
        await tester.pumpAndSettle();
        expect(
          container.read(playerSessionProvider)!.torrents,
          contains('tt1'),
        );
      },
    );
  }

  testWidgets('a title not out yet waits for a choice, whatever matches', (
    tester,
  ) async {
    final container = await _pump(
      tester,
      (_) async => [fakeRelease(1)],
      settings: const AppSettings(
        torrents: TorrentSettings(reviewExactMatches: false),
      ),
      early: true,
    );
    await tester.pump(_autoActionDelay * 2);
    expect(
      find.textContaining(
        'Not out until Mar 14, 2999. Results may be fake or trailers.',
      ),
      findsOneWidget,
    );
    expect(find.text('Choose a torrent'), findsOneWidget);
    expect(find.text('Download'), findsOneWidget);
    expect(container.read(playerSessionProvider), isNull);
    await tester.tap(find.text('Play'));
    await tester.pumpAndSettle();
    expect(container.read(playerSessionProvider)!.torrents, contains('tt1'));
  });

  testWidgets('the warning outlasts an offer made before playback', (
    tester,
  ) async {
    final c = await _pump(tester, (_) async => [fakeRelease(1)]);
    final launch = c.read(playbackLaunchProvider.notifier)..cancel();
    await tester.pumpAndSettle();
    final offer = Completer<void>();
    launch.beforePlayback = () {
      launch.beforePlayback = null;
      return offer.future;
    };
    launch.start(PlayTitle(fakeTitle(1)), early: 'Not out yet.');
    await tester.pump();
    expect(c.read(playbackLaunchProvider), isNull);
    offer.complete();
    await tester.pump();
    expect(c.read(playbackLaunchProvider)!.early, 'Not out yet.');
    launch.cancel();
  });

  testWidgets('touching the dialog stops the countdown', (tester) async {
    final container = await _pump(
      tester,
      (_) async => [fakeRelease(1), fakeRelease(2, resolution: 720)],
    );
    await tester.tap(find.text('Show 1 more'));
    await tester.pump(_autoActionDelay * 2);
    expect(find.text('Play'), findsOneWidget);
    expect(container.read(playerSessionProvider), isNull);

    await tester.tap(find.byType(TorrentOption).last);
    await tester.pump();
    await tester.tap(find.text('Play'));
    await tester.pumpAndSettle();
    final torrent = container.read(playerSessionProvider)!.torrents['tt1']!;
    expect(torrent.release.resolution, 720);
  });

  testWidgets('a key a focused control keeps still stops the countdown', (
    tester,
  ) async {
    final container = await _pump(
      tester,
      (_) async => [fakeRelease(1), fakeRelease(2, resolution: 720)],
    );
    Focus.of(tester.element(find.text('Show 1 more'))).requestFocus();
    await tester.pump();
    expect(find.textContaining('Play in'), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump(_autoActionDelay * 2);
    expect(container.read(playerSessionProvider), isNull);
    expect(find.text('Play'), findsOneWidget);
  });

  testWidgets('Play waits for a torrent the filters show', (tester) async {
    final container = await _pump(
      tester,
      (_) async => [fakeRelease(1), fakeRelease(2, resolution: 720)],
    );
    await tester.tap(find.text('Show 1 more'));
    await tester.pumpAndSettle();
    final filters = container.read(torrentFiltersProvider.notifier);
    filters.set(
      container
          .read(torrentFiltersProvider)
          .copyWith(qualities: {QualityBand.hd}),
    );
    await tester.pumpAndSettle();
    expect(find.byType(TorrentOption), findsOneWidget);
    await tester.tap(find.text('Play'), warnIfMissed: false);
    await tester.pump();
    expect(container.read(playerSessionProvider), isNull);
    await tester.tap(find.byType(TorrentOption));
    await tester.pump();
    await tester.tap(find.text('Play'));
    await tester.pumpAndSettle();
    expect(
      container
          .read(playerSessionProvider)!
          .torrents['tt1']!
          .release
          .resolution,
      720,
    );
  });

  testWidgets('more torrents can be sorted and filtered', (tester) async {
    await _pump(
      tester,
      (_) async => [
        fakeRelease(1, name: 'Title 1 2026 1080p WEB-DL x264'),
        fakeRelease(2, name: 'Title 1 2026 720p HDTV x264', resolution: 720),
        fakeRelease(
          3,
          name: 'Title 1 2026 2160p BluRay x265',
          resolution: 2160,
        ),
      ],
    );
    await tester.tap(find.text('Show 2 more'));
    await tester.pump();
    expect(find.byType(TorrentOption), findsNWidgets(3));
    expect(find.text('3 torrents'), findsOneWidget);

    await tester.tap(find.text('Filters'));
    await tester.pump();
    await tester.tap(find.text('Any quality'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('720p · 1'));
    await tester.pump();
    // Escape would cancel the launch; a tap outside closes the menu.
    await tester.tap(find.text('Ready to play'));
    await tester.pumpAndSettle();
    expect(find.byType(TorrentOption), findsOneWidget);
    expect(find.text('1 of 3 torrents'), findsOneWidget);
    expect(find.text('Filters · 1'), findsOneWidget);

    // Folded away, the filter stays visible as a chip that removes it.
    await tester.tap(find.text('Filters · 1'));
    await tester.pump();
    await tester.tap(find.text('720p'));
    await tester.pump();
    expect(find.byType(TorrentOption), findsNWidgets(3));
  });

  testWidgets('a close match explains itself and waits', (tester) async {
    final container = await _pump(
      tester,
      (_) async => [fakeRelease(1, resolution: 720)],
    );
    expect(find.text('Closest match'), findsOneWidget);
    expect(find.textContaining('Not available in 1080p.'), findsOneWidget);
    await tester.pump(_autoActionDelay * 2);
    expect(find.byType(LaunchDialog), findsOneWidget);
    expect(container.read(playerSessionProvider), isNull);
  });

  testWidgets('a miss can be searched under another title', (tester) async {
    final container = await _pump(
      tester,
      (q) async =>
          q.title == 'Other' ? [fakeRelease(1, name: 'Other 2026')] : [],
    );
    expect(find.text('Couldn’t find a torrent'), findsOneWidget);
    await tester.enterText(find.byType(EditableText), 'Other');
    await tester.tap(find.text('Search'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Ready to play'), findsOneWidget);
    expect(container.read(playbackLaunchProvider)!.query!.title, 'Other');
  });

  testWidgets('Escape cancels the launch', (tester) async {
    final container = await _pump(tester, (_) async => [fakeRelease(1)]);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(LaunchDialog), findsNothing);
    expect(container.read(playbackLaunchProvider), isNull);
    await tester.pump(_autoActionDelay);
    expect(container.read(playerSessionProvider), isNull);
  });

  testWidgets('a downloaded title opens the player without a search', (
    tester,
  ) async {
    final file = File(
      '${Directory.systemTemp.createTempSync('sentorr-launch-').path}/t.mkv',
    )..writeAsBytesSync([0]);
    addTearDown(() => file.parent.deleteSync(recursive: true));
    var searched = false;
    final container = await _pump(
      tester,
      (_) async {
        searched = true;
        return [fakeRelease(1)];
      },
      library: [
        LibraryEntry(
          item: PlaybackItem(title: fakeTitle(1)),
          downloadId: 'd1',
          release: fakeRelease(1),
          fileIndex: 0,
          path: file.path,
          addedAt: DateTime(2026),
        ),
      ],
      downloads: [
        DownloadItem(
          id: 'd1',
          job: TorrentDownloadJob(
            title: 'Title 1',
            magnet: Uri.parse('magnet:?xt=urn:btih:1'),
            destinationDirectory: file.parent.path,
          ),
          status: DownloadStatus.completed,
          files: const [DownloadFileProgress(0, 't.mkv', 1, 1)],
        ),
      ],
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(LaunchDialog), findsNothing);
    expect(searched, isFalse);
    expect(container.read(playerSessionProvider)!.current!.id, 'tt1');
  });

  testWidgets('a copy on another device plays when the countdown ends', (
    tester,
  ) async {
    var searched = false;
    final container = await _pump(tester, (_) async {
      searched = true;
      return [fakeRelease(1)];
    }, peer: 'Laptop');
    expect(find.text('Play from Laptop?'), findsOneWidget);
    expect(find.text('Play in 4s'), findsOneWidget);
    expect(container.read(playerSessionProvider), isNull);

    await tester.pump(_autoActionDelay);
    await tester.pumpAndSettle();
    expect(find.byType(LaunchDialog), findsNothing);
    expect(searched, isFalse);
    final session = container.read(playerSessionProvider)!;
    expect(session.current!.id, 'tt1');
    expect(session.torrents, isEmpty);
  });

  testWidgets('partial peer data is offered before a torrent search', (
    tester,
  ) async {
    var searched = false;
    final container = await _pump(
      tester,
      (_) async {
        searched = true;
        return [fakeRelease(1)];
      },
      peer: 'Laptop',
      buffered: true,
    );
    expect(find.text('Play from Laptop?'), findsOneWidget);
    expect(
      find.textContaining('part of this video downloaded'),
      findsOneWidget,
    );
    expect(container.read(playerSessionProvider), isNull);
    await tester.tap(find.text('Stream instead'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(searched, isTrue);
  });

  testWidgets('or a torrent is streamed instead', (tester) async {
    final container = await _pump(
      tester,
      (_) async => [fakeRelease(1)],
      peer: 'Laptop',
    );
    await tester.tap(find.text('Stream instead'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Ready to play'), findsOneWidget);
    expect(find.text('Play in 4s'), findsOneWidget);

    await tester.pump(_autoActionDelay);
    await tester.pumpAndSettle();
    expect(container.read(playerSessionProvider)!.torrents, contains('tt1'));
  });

  testWidgets('only an episode still to air offers to search anyway', (
    tester,
  ) async {
    final c = await _pump(tester, (_) async => [fakeRelease(1)]);
    c.read(playbackLaunchProvider.notifier).cancel();
    await tester.pumpAndSettle();
    Future<void> show(int year) => tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          theme: buildSentorrTheme(Brightness.dark),
          home: Scaffold(
            body: SingleChildScrollView(
              child: EpisodePreview(
                series: fakeTitle(2, series: true),
                season: 1,
                episode: ImdbEpisode(
                  title: fakeTitle(3),
                  episodeNumber: 4,
                  releaseDate: ImdbDate(year: year, month: 1, day: 1),
                ),
                artwork: const SizedBox(),
                onOpen: null,
                onPlay: () {},
              ),
            ),
          ),
        ),
      ),
    );
    await show(2020);
    expect(find.text('Play episode'), findsOneWidget);
    expect(find.text('Search anyway'), findsNothing);
    await show(2999);
    await tester.tap(find.text('Search anyway'));
    await tester.pump();
    final launch = c.read(playbackLaunchProvider)!;
    expect(launch.early, startsWith('Not out until Jan 1, 2999.'));
    expect(launch.request.subject.id, 'tt3');
    c.read(playbackLaunchProvider.notifier).cancel();
  });
}
