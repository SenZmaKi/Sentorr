import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/app/services.dart';
import 'package:sentorr/downloads/manager.dart';
import 'package:sentorr/downloads/models.dart';
import 'package:sentorr/imdb/models.dart';
import 'package:sentorr/library/download_place.dart';
import 'package:sentorr/library/models.dart';
import 'package:sentorr/library/planner.dart';
import 'package:sentorr/notifications/notification_service.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/settings/models.dart';
import 'package:sentorr/ui/components/app_shell.dart';
import 'package:sentorr/ui/components/link_destination.dart';
import 'package:sentorr/ui/components/notification_taps.dart';
import 'package:sentorr/ui/pages/downloads/downloads_page.dart';
import 'package:sentorr/ui/shared/theme/theme.dart';
import 'package:sentorr/ui/shared/title_route.dart';

import '../support/fake_following.dart';
import '../support/fake_history.dart';
import '../support/fake_imdb.dart';
import '../support/fake_library.dart';
import '../support/fake_lists.dart';
import '../support/fake_planner.dart';
import '../support/fake_sync.dart';
import '../support/fake_torrents.dart';

final _series = fakeTitle(2, series: true);

LibraryEntry _entry(String root, int season, int n) => LibraryEntry(
  item: PlaybackItem(
    title: ImdbTitle(id: 'tt9$season$n', title: 'Episode $season-$n'),
    series: _series,
    season: season,
    episode: n,
  ),
  downloadId: 'd$season$n',
  release: fakeRelease(season * 100 + n),
  fileIndex: 0,
  path: '$root/$season-$n.mkv',
  addedAt: DateTime(2026),
);

DownloadItem _download(LibraryEntry e, DownloadStatus status) => DownloadItem(
  id: e.downloadId,
  job: TorrentDownloadJob(
    title: e.downloadId,
    magnet: Uri.parse('magnet:?xt=urn:btih:${e.downloadId}'),
    destinationDirectory: '/downloads',
  ),
  status: status,
  files: [
    DownloadFileProgress(
      0,
      'x.mkv',
      100,
      status == DownloadStatus.completed ? 100 : 50,
    ),
  ],
);

class _Go extends ConsumerWidget {
  const _Go(this.place);
  final DownloadPlace place;

  @override
  Widget build(BuildContext context, WidgetRef ref) => TextButton(
    onPressed: () => ref.showDownloads(place),
    child: const Text('Go'),
  );
}

Future<ProviderContainer> _pump(
  WidgetTester tester, {
  required DownloadPlace place,
  NotificationService? notifications,
}) async {
  tester.view.physicalSize = const Size(1280, 700);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final root = Directory.systemTemp.createTempSync('sentorr-links-');
  addTearDown(() => root.deleteSync(recursive: true));
  final library = [
    for (final season in [1, 2, 3])
      for (var n = 1; n <= 8; n++) _entry(root.path, season, n),
  ];
  // Only a file that is there counts as downloaded.
  for (final e in library) {
    File(e.path).writeAsStringSync('fixture');
  }
  final container = ProviderContainer(
    overrides: [
      initialSettingsProvider.overrideWithValue(const AppSettings()),
      ...followedSeriesOverrides(),
      ...syncOverrides(),
      ...watchListsOverrides(),
      ...watchHistoryOverrides(),
      ...libraryOverrides(library),
      imdbRepositoryProvider.overrideWithValue(FakeImdbRepository()),
      downloadPlannerProvider.overrideWithValue(FakePlanner()),
      downloadsProvider.overrideWith(
        (ref) => Stream.value([
          for (final e in library)
            _download(
              e,
              e.item.season == 1
                  ? DownloadStatus.paused
                  : DownloadStatus.completed,
            ),
        ]),
      ),
      if (notifications != null)
        notificationServiceProvider.overrideWithValue(notifications),
    ],
  );
  addTearDown(container.dispose);
  Widget shell = AppShell(
    pages: {
      AppDestination.home: _Go(place),
      AppDestination.downloads: const DownloadsPage(),
    },
    titlePage: (route) => Text('Page of ${route.title.title}'),
    personPage: (_) => const SizedBox(),
  );
  if (notifications != null) shell = NotificationTaps(child: shell);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: buildSentorrTheme(Brightness.dark),
        home: shell,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

/// Whether [text] is inside something outlined right now.
bool _outlined(WidgetTester tester, String text) => find
    .ancestor(
      of: find.textContaining(text),
      matching: find.byType(LinkDestination),
    )
    .evaluate()
    .any((e) {
      final box = tester.widget<DecoratedBox>(
        find
            .descendant(
              of: find.byWidget(e.widget),
              matching: find.byType(DecoratedBox),
            )
            .first,
      );
      return (box.decoration as BoxDecoration).border!.top.color.a > 0;
    });

/// Whether [text] is outlined at any point while the page settles.
Future<bool> _pulses(WidgetTester tester, String text) async {
  var seen = false;
  for (var i = 0; i < 40; i++) {
    await tester.pump(const Duration(milliseconds: 70));
    seen = seen || _outlined(tester, text);
  }
  await tester.pumpAndSettle();
  return seen;
}

void _expectOnScreen(WidgetTester tester, String text) {
  final rect = tester.getRect(find.textContaining(text).first);
  expect(rect.top, greaterThanOrEqualTo(0));
  expect(rect.bottom, lessThanOrEqualTo(700));
}

void main() {
  testWidgets('a finished episode is found in Complete and outlined once', (
    tester,
  ) async {
    final container = await _pump(tester, place: const DownloadedItem('tt936'));
    await tester.tap(find.text('Go'));
    expect(await _pulses(tester, 'Episode 3-6'), isTrue);
    _expectOnScreen(tester, 'Episode 3-6');
    expect(find.textContaining('Episode 1-1'), findsNothing);
    expect(_outlined(tester, 'Episode 3-6'), isFalse);
    expect(container.read(downloadsRevealProvider), isNull);

    // Leaving and coming back is no longer about it.
    container.read(appDestinationProvider.notifier).go(AppDestination.home);
    await tester.pumpAndSettle();
    container
        .read(appDestinationProvider.notifier)
        .go(AppDestination.downloads);
    expect(await _pulses(tester, 'Episode 3-6'), isFalse);
  });

  testWidgets('a season on its way is found in Ongoing', (tester) async {
    final container = await _pump(
      tester,
      place: DownloadedSeason(_series.id, 1),
    );
    await tester.tap(find.text('Go'));
    await tester.pumpAndSettle();
    _expectOnScreen(tester, 'Episode 1-1');
    expect(find.textContaining('Episode 3-1'), findsNothing);
    expect(container.read(downloadsRevealProvider), isNull);
  });

  testWidgets('a download that is gone just opens the page', (tester) async {
    final container = await _pump(tester, place: const DownloadedItem('gone'));
    await tester.tap(find.text('Go'));
    await tester.pumpAndSettle();
    expect(container.read(appDestinationProvider), AppDestination.downloads);
    expect(container.read(downloadsRevealProvider), isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('notifications open what they are about', (tester) async {
    final notifications = _Taps();
    addTearDown(notifications.dispose);
    final container = await _pump(
      tester,
      place: const DownloadedItem('gone'),
      notifications: notifications,
    );
    notifications.tap(DownloadsTarget(DownloadedSeason(_series.id, 2)));
    await tester.pumpAndSettle();
    expect(container.read(appDestinationProvider), AppDestination.downloads);
    _expectOnScreen(tester, 'Episode 2-1');

    // Not followed, but named.
    notifications.tap(
      const SeriesTarget('tt77', title: 'Gone', season: 4, episodeId: 'tt78'),
    );
    await tester.pumpAndSettle();
    final route = container.read(openRoutesProvider).single as TitleRoute;
    expect(route.title.title, 'Gone');
    expect((route.season, route.episodeId), (4, 'tt78'));

    // An open title moves to the next one rather than stacking.
    notifications.tap(
      const SeriesTarget('tt77', title: 'Gone', season: 4, episodeId: 'tt79'),
    );
    await tester.pumpAndSettle();
    final moved = container.read(openRoutesProvider).single as TitleRoute;
    expect(moved.episodeId, 'tt79');
  });
}

class _Taps extends NotificationService {
  final _controller = StreamController<NotificationTarget>.broadcast();

  @override
  Stream<NotificationTarget> get taps => _controller.stream;

  @override
  List<NotificationTarget> takePendingTargets() => const [];

  void tap(NotificationTarget target) => _controller.add(target);
}
