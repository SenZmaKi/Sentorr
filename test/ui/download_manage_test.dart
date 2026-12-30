import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/app/services.dart';
import 'package:sentorr/downloads/manager.dart';
import 'package:sentorr/downloads/models.dart';
import 'package:sentorr/downloads/queue.dart';
import 'package:sentorr/following/auto_download_skips.dart';
import 'package:sentorr/library/download_place.dart';
import 'package:sentorr/library/group_offline.dart';
import 'package:sentorr/library/models.dart';
import 'package:sentorr/library/notifier.dart';
import 'package:sentorr/library/pending_downloads.dart';
import 'package:sentorr/library/planner.dart';
import 'package:sentorr/library/torrent_changes.dart';
import 'package:sentorr/lists/models.dart';
import 'package:sentorr/lists/notifier.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/player/torrent_search.dart';
import 'package:sentorr/settings/models.dart';
import 'package:sentorr/shared/errors/error_reports.dart';
import 'package:sentorr/shared/persistence/json_file_store.dart';
import 'package:sentorr/sync/served_files.dart';
import 'package:sentorr/ui/components/group_download_button.dart';
import 'package:sentorr/ui/components/toggle.dart';
import 'package:sentorr/ui/pages/downloads/download_row.dart';
import 'package:sentorr/ui/components/buttons.dart';
import 'package:sentorr/ui/pages/downloads/downloads_page.dart';
import 'package:sentorr/ui/shared/list_removal.dart';
import 'package:sentorr/ui/shared/theme/theme.dart';
import 'package:sentorr/ui/shared/title_route.dart';

import '../support/fake_collections.dart';
import '../support/fake_following.dart';
import '../support/fake_history.dart';
import '../support/fake_lists.dart';
import '../support/fake_imdb.dart';
import '../support/fake_library.dart';
import '../support/fake_planner.dart';
import '../support/fake_queue.dart';
import '../support/fake_search.dart';
import '../support/fake_sync.dart';
import '../support/fake_torrents.dart';

const _mb = 1024 * 1024;
final _series = fakeTitle(2, series: true);

void main() {
  late Directory root;
  late FakeQueue queue;
  late StreamController<List<DownloadItem>> published;
  late ProviderContainer container;
  String? refusal;
  late List<String> changed;
  late Completer<void> changing;
  void Function()? commit;

  setUp(() {
    refusal = null;
    changed = [];
    changing = Completer();
    root = Directory.systemTemp.createTempSync('sentorr-manage-');
    queue = FakeQueue(root);
    published = StreamController.broadcast();
  });
  tearDown(() async {
    await published.close();
    root.deleteSync(recursive: true);
  });

  LibraryEntry entry(
    int n, {
    LibraryOrigin origin = LibraryOrigin.manual,
    bool episode = false,
    bool onDisk = true,
  }) {
    final title = fakeTitle(10 + n);
    final file = File('${root.path}/${title.id}/${title.id}.mkv');
    if (onDisk) {
      file
        ..createSync(recursive: true)
        ..writeAsStringSync('video');
    }
    return LibraryEntry(
      item: episode
          ? PlaybackItem(title: title, series: _series, season: 1, episode: n)
          : PlaybackItem(title: title),
      downloadId: 'd$n',
      release: fakeRelease(n),
      fileIndex: 0,
      path: file.path,
      addedAt: DateTime(2026),
      origin: origin,
    );
  }

  DownloadItem download(int n, DownloadStatus status, {int done = 50}) =>
      DownloadItem(
        id: 'd$n',
        job: TorrentDownloadJob(
          title: 'd$n',
          magnet: Uri.parse('magnet:?xt=urn:btih:$n'),
          destinationDirectory: root.path,
        ),
        status: status,
        files: [DownloadFileProgress(0, 'x.mkv', 100 * _mb, done * _mb)],
      );

  Future<void> pump(
    WidgetTester tester,
    List<LibraryEntry> library,
    List<DownloadItem> downloads, {
    Map<String, String> places = const {},
    Size size = const Size(1280, 900),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    queue.held = downloads;
    container = ProviderContainer(
      overrides: [
        initialSettingsProvider.overrideWithValue(const AppSettings()),
        ...followedSeriesOverrides(),
        ...watchHistoryOverrides(),
        ...watchingOverrides(const []),
        ...syncOverrides(),
        ...libraryOverrides(library),
        collectionPlaces(places),
        imdbRepositoryProvider.overrideWithValue(FakeImdbRepository()),
        torrentSearchProvider.overrideWithValue(
          FakeSearch(
            fallback: [
              fakeRelease(1),
              fakeRelease(7, name: 'Another 2160p'),
            ],
          ).call,
        ),
        downloadPlannerProvider.overrideWithValue(FakePlanner()),
        changeRefusalProvider.overrideWithValue((_) => refusal),
        changeTorrentProvider.overrideWithValue((
          entry,
          torrent, {
          required cancel,
          onCommit,
        }) async {
          changed.add(torrent.release.infoHash);
          commit = onCommit;
          await Future.any([
            changing.future,
            cancel.whenCancel.then((error) => throw error),
          ]);
        }),
        downloadsProvider.overrideWith((ref) async* {
          yield queue.items;
          yield* published.stream;
        }),
        downloadQueueProvider.overrideWithValue(queue),
        downloadsDirectoryProvider.overrideWithValue(root.path),
        autoDownloadSkipsStoreProvider.overrideWithValue(
          JsonFileStore(File('${root.path}/skips.json')),
        ),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: buildSentorrTheme(Brightness.dark),
          home: const Scaffold(body: DownloadsPage()),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// Lets real file work started by a handler finish between frames.
  Future<void> cleanup(WidgetTester tester, {bool Function()? until}) async {
    for (var n = 0; n < (until == null ? 60 : 1000); n++) {
      if (until?.call() ?? false) break;
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump();
    }
    await tester.pumpAndSettle();
  }

  testWidgets('removing from lists cancels downloads only when asked to', (
    tester,
  ) async {
    final going = entry(1, episode: true), done = entry(2, episode: true);
    final other = entry(3);
    await pump(
      tester,
      [going, done, other],
      [
        download(1, DownloadStatus.downloading),
        download(2, DownloadStatus.completed, done: 100),
        download(3, DownloadStatus.downloading),
      ],
    );
    final lists = container.read(watchListsProvider.notifier);
    Future<void> remove({required bool cancel}) async {
      await lists.set(_series, WatchStatus.planned);
      await tester.pumpAndSettle();
      unawaited(
        removeFromLists(tester.element(find.byType(DownloadsPage)), _series),
      );
      await tester.pumpAndSettle();
      final choice = find.byWidgetPredicate(
        (w) =>
            w is SToggle &&
            w.semanticLabel == 'Also cancel its unfinished download',
      );
      expect(tester.widget<SToggle>(choice).value, isFalse);
      if (cancel) await tester.tap(choice);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Remove'));
      await cleanup(tester);
      expect(container.read(watchStatusProvider(_series.id)), isNull);
    }

    await remove(cancel: false);
    expect(queue.cancelled, isEmpty);
    expect(container.read(libraryProvider), hasLength(3));

    await remove(cancel: true);
    expect(queue.cancelled, ['d1']);
    expect(
      [for (final e in container.read(libraryProvider)) e.downloadId],
      ['d2', 'd3'],
    );
    expect(File(done.path).existsSync(), isTrue);
  });

  testWidgets('one that finishes while Cancel is asked is not deleted', (
    tester,
  ) async {
    final film = entry(1);
    await pump(tester, [film], [download(1, DownloadStatus.downloading)]);
    await tester.tap(find.byTooltip('Cancel download'));
    await tester.pumpAndSettle();
    queue.put(download(1, DownloadStatus.completed, done: 100));
    await tester.tap(find.text('Cancel download'));
    await cleanup(tester);
    // Asked again, as the finished file it now is.
    expect(find.text('It finished. Delete it anyway?'), findsOneWidget);
    expect(File(film.path).existsSync(), isTrue);
    await tester.tap(find.text('Keep it'));
    await cleanup(tester);
    expect(File(film.path).existsSync(), isTrue);
    expect(container.read(libraryProvider), hasLength(1));
  });

  testWidgets('one that finishes as the queue cancels it is kept', (
    tester,
  ) async {
    final film = entry(1);
    await pump(tester, [film], [download(1, DownloadStatus.downloading)]);
    queue.onCancel = (_) =>
        queue.put(download(1, DownloadStatus.completed, done: 100));
    await tester.tap(find.byTooltip('Cancel download'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel download'));
    await cleanup(tester);
    expect(queue.cancelled, ['d1']);
    expect(File(film.path).existsSync(), isTrue);
    expect(container.read(libraryProvider), hasLength(1));
  });

  testWidgets('an entry replaced while Delete is asked stays', (tester) async {
    final film = entry(1);
    await pump(
      tester,
      [film],
      [download(1, DownloadStatus.completed, done: 100)],
    );
    await tester.tap(find.byTooltip('Delete download'));
    await tester.pumpAndSettle();
    final other = LibraryEntry(
      item: film.item,
      downloadId: 'other',
      release: fakeRelease(9),
      fileIndex: 0,
      path: film.path,
      addedAt: film.addedAt,
    );
    await container.read(libraryProvider.notifier).add(other);
    await tester.tap(find.text('Delete'));
    await cleanup(tester);
    expect(File(film.path).existsSync(), isTrue);
    expect(container.read(libraryProvider).single.downloadId, 'other');
  });

  testWidgets('removing a failed download with data asks first', (
    tester,
  ) async {
    final film = entry(1);
    await pump(tester, [film], [download(1, DownloadStatus.failed)]);
    await tester.tap(find.byTooltip('Remove'));
    await tester.pumpAndSettle();
    expect(find.textContaining('50 MB already downloaded'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await cleanup(tester);
    expect(File(film.path).existsSync(), isTrue);
    await tester.tap(find.byTooltip('Remove'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove'));
    await cleanup(tester, until: () => container.read(libraryProvider).isEmpty);
    expect(File(film.path).existsSync(), isFalse);
    expect(container.read(libraryProvider), isEmpty);
  });

  testWidgets('Try again goes on with the failed download', (tester) async {
    final film = entry(1);
    await pump(tester, [film], [download(1, DownloadStatus.failed)]);
    await tester.tap(find.byTooltip('Try again'));
    await cleanup(tester, until: () => queue.resumed.isNotEmpty);
    expect(queue.resumed, ['d1']);
    expect(File(film.path).existsSync(), isTrue);
    expect(container.read(libraryProvider), hasLength(1));
  });

  testWidgets('cancelling an automatic episode leaves it out for good', (
    tester,
  ) async {
    final auto = entry(1, origin: LibraryOrigin.series, episode: true);
    await pump(tester, [auto], [download(1, DownloadStatus.downloading)]);
    await tester.tap(find.byTooltip('Cancel download'));
    await tester.pumpAndSettle();
    expect(find.textContaining('skip it from now on'), findsOneWidget);
    await tester.tap(find.text('Cancel download'));
    await cleanup(tester, until: () => container.read(libraryProvider).isEmpty);
    expect(container.read(libraryProvider), isEmpty);
    expect(container.read(autoDownloadSkipsProvider).contains(auto.id), isTrue);
  });

  testWidgets('an automatic episode can be kept', (tester) async {
    final auto = entry(1, origin: LibraryOrigin.series, episode: true);
    await pump(
      tester,
      [auto],
      [download(1, DownloadStatus.completed, done: 100)],
    );
    await tester.tap(find.byTooltip('Keep download'));
    await cleanup(tester);
    expect(container.read(libraryProvider).single.origin, LibraryOrigin.manual);
    expect(find.byTooltip('Keep download'), findsNothing);
  });

  testWidgets('the tab it opened on stays as the last download finishes', (
    tester,
  ) async {
    final film = entry(1);
    await pump(tester, [film], [download(1, DownloadStatus.downloading)]);
    expect(find.byTooltip('Pause download'), findsOneWidget);
    queue.put(download(1, DownloadStatus.completed, done: 100));
    published.add(queue.items);
    await tester.pumpAndSettle();
    expect(find.text('Nothing downloading'), findsOneWidget);
    expect(find.text('Complete  1'), findsOneWidget);
  });

  testWidgets('only smart downloads open the Smart tab', (tester) async {
    await pump(
      tester,
      [entry(1, origin: LibraryOrigin.smart)],
      [download(1, DownloadStatus.downloading)],
    );
    expect(find.byTooltip('Remove and pick something else'), findsOneWidget);
  });

  testWidgets('a request not queued yet is listed and can be cancelled', (
    tester,
  ) async {
    await pump(tester, [], []);
    final item = PlaybackItem(title: fakeTitle(7));
    var cancelled = false;
    container
        .read(pendingDownloadsProvider.notifier)
        .set(
          PendingDownload(
            item,
            PendingStage.preparing,
            cancel: () => cancelled = true,
          ),
        );
    await tester.pumpAndSettle();
    expect(find.text(item.name), findsOneWidget);
    expect(find.text('Preparing'), findsOneWidget);
    await tester.tap(find.byTooltip('Cancel download'));
    expect(cancelled, isTrue);
  });

  testWidgets('a copied file shows its size without a queue record', (
    tester,
  ) async {
    final film = entry(1);
    final copied = LibraryEntry(
      item: film.item,
      downloadId: 'copy:laptop:1',
      release: film.release,
      fileIndex: 0,
      path: film.path,
      addedAt: film.addedAt,
      bytes: 700 * _mb,
    );
    await pump(tester, [copied], []);
    expect(find.text('700 MB'), findsOneWidget);
    expect(find.textContaining('700 MB · plays'), findsOneWidget);
  });

  testWidgets('a delete waiting on a reader shows it and can be undone', (
    tester,
  ) async {
    final film = entry(1);
    await pump(
      tester,
      [film],
      [download(1, DownloadStatus.completed, done: 100)],
    );
    final reading = Completer<void>();
    final read = container
        .read(servedFilesProvider)
        .during(film.path, () => reading.future);
    await tester.tap(find.byTooltip('Delete download'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await cleanup(tester);
    expect(
      find.textContaining('a paired device is reading it'),
      findsOneWidget,
    );
    await tester.tap(find.byTooltip("Don't delete"));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Delete download'), findsOneWidget);
    reading.complete();
    await read;
    expect(File(film.path).existsSync(), isTrue);
  });

  testWidgets('rows sharing a torrent say its speed is not their own', (
    tester,
  ) async {
    DownloadItem at(int n) => download(
      n,
      DownloadStatus.downloading,
    ).copyWith(infoHash: 'pack', downloadBytesPerSecond: _mb.toDouble());
    await pump(
      tester,
      [entry(1, episode: true), entry(2, episode: true)],
      [at(1), at(2)],
    );
    expect(find.text('1.0 MB/s for the torrent'), findsNWidgets(2));
    // The season adds it up once, and alone says when all is done.
    expect(find.text('1.0 MB/s'), findsOneWidget);
    expect(find.textContaining('left'), findsOneWidget);
  });

  testWidgets('cancelling a collection keeps a movie that just finished', (
    tester,
  ) async {
    final first = entry(1), second = entry(2);
    await pump(
      tester,
      [first, second],
      [
        download(1, DownloadStatus.downloading),
        download(2, DownloadStatus.downloading),
      ],
      places: {first.id: '2003-07-09', second.id: '2006-07-07'},
    );
    await tester.tap(find.byTooltip('Cancel collection'));
    await tester.pumpAndSettle();
    queue.put(download(1, DownloadStatus.completed, done: 100));
    await tester.tap(find.text('Cancel collection'));
    await cleanup(
      tester,
      until: () => container.read(libraryProvider).length == 1,
    );
    expect(container.read(libraryProvider).single.id, first.id);
    expect(File(first.path).existsSync(), isTrue);
    expect(File(second.path).existsSync(), isFalse);
  });

  Future<void> confirmDelete(
    WidgetTester tester,
    String label,
    int left,
  ) async {
    await tester.tap(find.text(label));
    await cleanup(
      tester,
      until: () => container.read(libraryProvider).length == left,
    );
    expect(container.read(libraryProvider), hasLength(left));
  }

  testWidgets('deleting a finished season removes only its files', (
    tester,
  ) async {
    final auto = entry(1, origin: LibraryOrigin.series, episode: true);
    final own = entry(2, episode: true), film = entry(3);
    await pump(
      tester,
      [auto, own, film],
      [
        for (final n in [1, 2, 3])
          download(n, DownloadStatus.completed, done: 100),
      ],
    );
    await tester.tap(find.byTooltip('Delete season 1'));
    await tester.pumpAndSettle();
    expect(find.textContaining('2 downloaded episodes'), findsOneWidget);
    expect(find.textContaining('(200 MB)'), findsOneWidget);
    expect(find.textContaining('will not do so again'), findsOneWidget);
    expect(find.textContaining('still downloading'), findsNothing);
    await confirmDelete(tester, 'Delete season', 1);
    expect(container.read(libraryProvider).single.id, film.id);
    expect(File(auto.path).existsSync(), isFalse);
    expect(File(own.path).existsSync(), isFalse);
    expect(File(film.path).existsSync(), isTrue);
    expect(container.read(autoDownloadSkipsProvider).contains(auto.id), isTrue);
    // New episodes may still download on their own.
    expect(queue.batchCancelled('${_series.id}:season:1'), isFalse);
  });

  testWidgets('deleting a season stops the episodes on their way', (
    tester,
  ) async {
    final done = entry(1, episode: true), moving = entry(2, episode: true);
    await pump(
      tester,
      [done, moving],
      [
        download(1, DownloadStatus.completed, done: 100),
        download(2, DownloadStatus.downloading),
      ],
    );
    await tester.tap(find.text('Complete  1'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Delete season 1'));
    await tester.pumpAndSettle();
    expect(find.textContaining('1 still downloading is stopped'), findsOne);
    // It finishes while the viewer is asked, and goes all the same.
    queue.put(download(2, DownloadStatus.completed, done: 100));
    await confirmDelete(tester, 'Delete season', 0);
    expect(File(done.path).existsSync(), isFalse);
    expect(File(moving.path).existsSync(), isFalse);
  });

  testWidgets('a season with episodes on their way refuses late ones', (
    tester,
  ) async {
    await pump(
      tester,
      [entry(1, episode: true), entry(2, episode: true)],
      [
        download(1, DownloadStatus.completed, done: 100),
        download(2, DownloadStatus.downloading),
      ],
    );
    await tester.tap(find.text('Complete  1'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Delete season 1'));
    await tester.pumpAndSettle();
    await confirmDelete(tester, 'Delete season', 0);
    expect(queue.batchCancelled('${_series.id}:season:1'), isTrue);
  });

  testWidgets('deleting a collection removes all its movies', (tester) async {
    final first = entry(1), second = entry(2), other = entry(3);
    await pump(
      tester,
      [first, second, other],
      [
        for (final n in [1, 2, 3])
          download(n, DownloadStatus.completed, done: 100),
      ],
      places: {first.id: '2003-07-09', second.id: '2006-07-07'},
    );
    await tester.tap(find.byTooltip('Delete collection'));
    await tester.pumpAndSettle();
    expect(find.textContaining('2 downloaded movies of Pirates'), findsOne);
    await confirmDelete(tester, 'Delete collection', 1);
    expect(container.read(libraryProvider).single.id, other.id);
    expect(File(first.path).existsSync(), isFalse);
    expect(File(second.path).existsSync(), isFalse);
  });

  testWidgets('headings of finished downloads open their pages', (
    tester,
  ) async {
    final first = entry(1), second = entry(2);
    await pump(
      tester,
      [first, second, entry(3, episode: true)],
      [
        for (final n in [1, 2, 3])
          download(n, DownloadStatus.completed, done: 100),
      ],
      places: {first.id: '2003-07-09', second.id: '2006-07-07'},
    );
    TitleRoute? opened() =>
        container.read(openRoutesProvider).lastOrNull as TitleRoute?;
    await tester.tap(find.text('Pirates'));
    expect(opened()?.title.id, first.id);
    await tester.tap(find.text(_series.title).first);
    expect(opened()?.title.id, _series.id);
    await tester.tap(find.text('Season 1'));
    expect(opened()?.season, 1);
  });

  testWidgets('a partly downloaded group offers the rest and Delete', (
    tester,
  ) async {
    await pump(tester, [], []);
    final film = entry(1);
    var rest = 0, deleted = 0;
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: buildSentorrTheme(Brightness.dark),
          home: Scaffold(
            body: GroupDownloadButton(
              group: GroupOffline(states: [Downloaded(film)]),
              complete: false,
              noun: 'season',
              name: 'season 1',
              place: const DownloadedSeason('tt1', 1),
              onDownload: () => rest++,
              onPause: (_) {},
              onCancel: () {},
              onDelete: () => deleted++,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Season 1 partly downloaded'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Download the rest'));
    await tester.pumpAndSettle();
    expect(rest, 1);
    await tester.tap(find.byTooltip('Season 1 partly downloaded'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete season'));
    await tester.pumpAndSettle();
    expect(deleted, 1);
  });

  group('several selected', () {
    Future<void> select(WidgetTester tester, List<LibraryEntry> entries) async {
      await tester.tap(find.text('Select'));
      await tester.pumpAndSettle();
      for (final e in entries) {
        await tester.tap(
          find.byWidgetPredicate((w) => w is DownloadRow && w.entry.id == e.id),
        );
        await tester.pumpAndSettle();
      }
    }

    testWidgets('are deleted across groups, one replaced meanwhile kept', (
      tester,
    ) async {
      final film = entry(1), episode = entry(2, episode: true);
      final other = entry(3), left = entry(4);
      await pump(
        tester,
        [film, episode, other, left],
        [
          for (final n in [1, 2, 3, 4])
            download(n, DownloadStatus.completed, done: 100),
        ],
      );
      await select(tester, [film, episode, other]);
      expect(find.text('3 selected'), findsOneWidget);
      expect(find.text('Pause'), findsNothing);
      await tester.tap(find.text('Delete downloads'));
      await tester.pumpAndSettle();
      expect(find.text('Delete 3 downloads?'), findsOneWidget);
      expect(find.textContaining('300 MB'), findsOneWidget);
      // Asked for anew while the question was open.
      await container
          .read(libraryProvider.notifier)
          .add(
            LibraryEntry(
              item: other.item,
              downloadId: 'new',
              release: other.release,
              fileIndex: 0,
              path: other.path,
              addedAt: other.addedAt,
              origin: other.origin,
            ),
          );
      await tester.tap(find.text('Delete 3 downloads'));
      await cleanup(
        tester,
        until: () => container.read(libraryProvider).length == 2,
      );
      expect(
        {for (final e in container.read(libraryProvider)) e.id},
        {other.id, left.id},
      );
      expect(File(film.path).existsSync(), isFalse);
      expect(File(other.path).existsSync(), isTrue);
      expect(find.textContaining('selected'), findsNothing);
    });

    testWidgets('pause those waiting first, past one that fails', (
      tester,
    ) async {
      final entries = [entry(1), entry(2), entry(3)];
      await pump(tester, entries, [
        download(1, DownloadStatus.downloading),
        download(2, DownloadStatus.queued),
        download(3, DownloadStatus.paused),
      ]);
      queue.unpausable.add('d2');
      await select(tester, entries);
      expect(find.text('Resume 1'), findsOneWidget);
      await tester.tap(find.text('Pause 2'));
      await tester.pumpAndSettle();
      expect(queue.paused, ['d1']);
      queue.unpausable.clear();
      queue.paused.clear();
      await select(tester, entries);
      await tester.tap(find.text('Pause 2'));
      await tester.pumpAndSettle();
      expect(queue.paused, ['d2', 'd1']);
    });

    testWidgets('are cancelled, one that just finished kept', (tester) async {
      final first = entry(1), second = entry(2);
      await pump(
        tester,
        [first, second],
        [
          download(1, DownloadStatus.downloading),
          download(2, DownloadStatus.downloading),
        ],
      );
      await select(tester, [first, second]);
      await tester.tap(find.text('Cancel downloads'));
      await tester.pumpAndSettle();
      expect(find.textContaining('The 100 MB already here'), findsOneWidget);
      queue.put(download(1, DownloadStatus.completed, done: 100));
      await tester.tap(find.text('Cancel 2 downloads'));
      await cleanup(
        tester,
        until: () => container.read(libraryProvider).length == 1,
      );
      expect(container.read(libraryProvider).single.id, first.id);
      expect(File(first.path).existsSync(), isTrue);
    });
  });

  group('changing torrent', () {
    Future<void> pick(WidgetTester tester) async {
      await tester.tap(find.byTooltip('Change torrent'));
      await tester.pumpAndSettle();
      final use = find.widgetWithText(SButton, 'Use this torrent');
      expect(find.text('Current torrent'), findsOneWidget);
      expect(find.textContaining('already downloaded is deleted'), findsOne);
      // The one it is on can't be chosen.
      await tester.tap(find.text(fakeRelease(1).name));
      await tester.pumpAndSettle();
      expect(tester.widget<SButton>(use).onPressed, isNull);
      await tester.tap(find.text('Another 2160p'));
      await tester.pumpAndSettle();
      await tester.tap(use);
      await tester.pumpAndSettle();
    }

    for (final status in [DownloadStatus.paused, DownloadStatus.failed]) {
      testWidgets('a ${status.name} download shows it and can keep its own', (
        tester,
      ) async {
        await pump(tester, [entry(1)], [download(1, status)]);
        await pick(tester);
        expect(changed, [fakeRelease(7).infoHash]);
        expect(find.text('Trying another torrent'), findsOneWidget);
        expect(find.byTooltip('Change torrent'), findsNothing);
        await tester.tap(find.byTooltip('Keep current torrent'));
        await tester.pumpAndSettle();
        expect(find.byTooltip('Change torrent'), findsOneWidget);
        expect(container.read(libraryProvider), hasLength(1));
      });
    }

    testWidgets('can no longer be stopped once the old one goes', (
      tester,
    ) async {
      // Made in the test's own zone, so it completes between its frames.
      changing = Completer();
      await pump(tester, [entry(1)], [download(1, DownloadStatus.downloading)]);
      await pick(tester);
      commit!();
      await tester.pumpAndSettle();
      expect(find.text('Changing torrent'), findsOneWidget);
      expect(find.byTooltip('Keep current torrent'), findsNothing);
      changing.complete();
      await tester.pumpAndSettle();
      expect(find.byTooltip('Change torrent'), findsOneWidget);
    });

    testWidgets('on a phone it is under More actions', (tester) async {
      await pump(
        tester,
        [entry(1)],
        [download(1, DownloadStatus.downloading)],
        size: const Size(390, 844),
      );
      expect(find.byTooltip('Change torrent'), findsNothing);
      await tester.tap(find.byTooltip('More actions'));
      await tester.pumpAndSettle();
      expect(find.text('Cancel download'), findsOneWidget);
      await tester.tap(find.text('Change torrent'));
      await tester.pumpAndSettle();
      expect(find.text('Use this torrent'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('one being streamed says so instead of asking', (tester) async {
      final reports = <ErrorReport>[];
      final listening = ErrorReports.stream.listen(reports.add);
      addTearDown(listening.cancel);
      refusal = 'It is being streamed. Stop watching it first.';
      await pump(tester, [entry(1)], [download(1, DownloadStatus.downloading)]);
      await tester.tap(find.byTooltip('Change torrent'));
      await tester.pumpAndSettle();
      expect(find.text('Use this torrent'), findsNothing);
      expect(reports.map((r) => r.message), contains(refusal));
      expect(changed, isEmpty);
    });
  });
}
