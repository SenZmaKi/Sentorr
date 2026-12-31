import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/app/services.dart';
import 'package:sentorr/downloads/manager.dart';
import 'package:sentorr/downloads/queue.dart';
import 'package:sentorr/downloads/repository.dart';
import 'package:sentorr/library/budget.dart';
import 'package:sentorr/library/models.dart';
import 'package:sentorr/library/notifier.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/settings/models.dart';
import 'package:sentorr/settings/notifier.dart';
import 'package:sentorr/settings/repository.dart';
import 'package:sentorr/shared/net/net.dart';
import 'package:sentorr/shared/persistence/json_file_store.dart';
import 'package:sentorr/watching/models.dart';

import '../support/fake_following.dart';
import '../support/fake_history.dart';
import '../support/fake_download_torrents.dart';
import '../support/fake_imdb.dart';
import '../support/fake_library.dart';
import '../support/fake_torrents.dart';
import '../support/fake_lists.dart';

class _NoSettingsFile implements SettingsRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

void main() {
  late Directory root;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('sentorr-budget-');
  });
  tearDown(() => root.delete(recursive: true));

  const spare = 500 * 1024 * 1024;
  PlaybackItem item(int n) => PlaybackItem(title: fakeTitle(n));

  LibraryEntry entry(
    int n, {
    LibraryOrigin origin = LibraryOrigin.manual,
    int bytes = 100,
    bool onDisk = true,
  }) {
    final file = File('${root.path}/tt$n.mkv');
    if (onDisk) file.writeAsStringSync('video');
    return LibraryEntry(
      item: item(n),
      downloadId: 'd$n',
      release: fakeRelease(n),
      fileIndex: 0,
      path: file.path,
      addedAt: DateTime(2026, 1, n),
      origin: origin,
      bytes: bytes,
    );
  }

  WatchEntry watched(int n) => WatchEntry.of(
    item(n),
    position: const Duration(minutes: 90),
    duration: const Duration(minutes: 90),
  );

  ProviderContainer container(
    List<LibraryEntry> library, {
    int budget = 300,
    List<WatchEntry> history = const [],
    int? free,
  }) {
    final network = NetworkClient(http2: false, logging: false);
    addTearDown(network.close);
    final c = ProviderContainer(
      overrides: [
        networkClientProvider.overrideWithValue(network),
        settingsRepositoryProvider.overrideWithValue(_NoSettingsFile()),
        initialSettingsProvider.overrideWithValue(
          AppSettings(downloads: DownloadPreferences(budgetBytes: budget)),
        ),
        ...libraryOverrides(library),
        if (free != null)
          freeSpaceProvider.overrideWithValue((_) async => spare + free),
        ...watchHistoryOverrides(history),
        ...followedSeriesOverrides(),
        ...watchingOverrides(const []),
        downloadQueueProvider.overrideWithValue(
          DownloadQueue(
            FakeTorrents(),
            DownloadRepository(JsonFileStore(File('${root.path}/q.json'))),
          ),
        ),
        downloadsDirectoryProvider.overrideWithValue(root.path),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  List<String> ids(ProviderContainer c) => [
    for (final e in c.read(libraryProvider)) e.id,
  ];

  test('holds room while it fits, counting what is held', () async {
    final c = container([entry(1)]);
    final budget = c.read(downloadBudgetProvider);
    await budget.hold(item(2), 100, LibraryOrigin.manual);
    expect((await budget.usage()).used, 200);
    await expectLater(
      budget.hold(item(3), 101, LibraryOrigin.series),
      throwsA(isA<DownloadBudgetFull>()),
    );
    budget.release('tt2');
    expect((await budget.usage()).used, 100);
  });

  test('a finished file deleted outside the app takes no room', () async {
    final c = container([entry(1), entry(2, onDisk: false)]);
    final budget = c.read(downloadBudgetProvider);
    expect((await budget.usage()).used, 100);
    await budget.hold(item(3), 200, LibraryOrigin.manual);
  });

  test('deletes the oldest watched automatic downloads to make room', () async {
    final c = container(
      [
        entry(1),
        entry(2, origin: LibraryOrigin.series),
        entry(3, origin: LibraryOrigin.smart),
      ],
      history: [watched(1), watched(2), watched(3)],
    );
    await c
        .read(downloadBudgetProvider)
        .hold(item(4), 100, LibraryOrigin.smart);
    expect(ids(c), ['tt1', 'tt3'], reason: 'the viewer keeps their own');
  });

  test('says what a lower budget would delete, deleting nothing', () async {
    final c = container(
      [entry(1), entry(2, origin: LibraryOrigin.series)],
      history: [watched(1), watched(2)],
    );
    final budget = c.read(downloadBudgetProvider);
    expect(await budget.freedBy(100), 100);
    expect(await budget.freedBy(200), 0);
    expect(ids(c), ['tt1', 'tt2']);
  });

  test('a full drive refuses what the budget would allow', () async {
    final c = container([entry(1)], budget: 10000, free: 150);
    final budget = c.read(downloadBudgetProvider);
    final folder = root.path;
    await budget.hold(item(2), 100, LibraryOrigin.manual, root: folder);
    // What is held is still to arrive, so only 50 are left.
    await expectLater(
      budget.hold(item(3), 100, LibraryOrigin.manual, root: folder),
      throwsA(
        isA<DownloadDiskFull>().having(
          (e) => e.message,
          'message',
          contains('only 50 B left'),
        ),
      ),
    );
    expect(c.read(budgetRequestsProvider), isEmpty);
    // Most of it is there already, e.g. from a stream.
    await budget.hold(
      item(3),
      100,
      LibraryOrigin.manual,
      root: folder,
      has: 60,
    );
  });

  test('watched automatic downloads on that drive make room on it', () async {
    final elsewhere = await Directory.systemTemp.createTemp('sentorr-other-');
    addTearDown(() => elsewhere.delete(recursive: true));
    final c = container(
      [entry(1), entry(2, origin: LibraryOrigin.series)],
      budget: 10000,
      history: [watched(1), watched(2)],
      free: 20,
    );
    final budget = c.read(downloadBudgetProvider);
    await expectLater(
      budget.hold(item(3), 100, LibraryOrigin.manual, root: elsewhere.path),
      throwsA(isA<DownloadDiskFull>()),
    );
    expect(ids(c), ['tt1', 'tt2'], reason: 'deleting them frees nothing there');
    await budget.hold(item(3), 100, LibraryOrigin.manual, root: root.path);
    expect(ids(c), ['tt1']);
  });

  test('a smart pick never displaces unwatched picks', () async {
    final c = container([
      entry(1),
      entry(2, origin: LibraryOrigin.smart),
      entry(3, origin: LibraryOrigin.smart),
    ]);
    await expectLater(
      c.read(downloadBudgetProvider).hold(item(4), 100, LibraryOrigin.smart),
      throwsA(isA<DownloadBudgetFull>()),
    );
    expect(ids(c), ['tt1', 'tt2', 'tt3']);
  });

  test('the viewer\'s downloads displace unwatched smart picks', () async {
    final c = container([
      entry(1),
      entry(2, origin: LibraryOrigin.smart),
      entry(3, origin: LibraryOrigin.series),
    ]);
    await c
        .read(downloadBudgetProvider)
        .hold(item(4), 100, LibraryOrigin.manual);
    expect(ids(c), ['tt1', 'tt3']);
  });

  test('asks the viewer to raise the budget when nothing can go', () async {
    final c = container([entry(1), entry(2)], budget: 250);
    final budget = c.read(downloadBudgetProvider);
    final requests = c.read(budgetRequestsProvider.notifier);

    final declined = budget.hold(item(3), 100, LibraryOrigin.manual);
    await pumpEventQueue();
    final asked = c.read(budgetRequestsProvider).single;
    expect((asked.bytes, asked.used, asked.budget), (100, 200, 250));
    requests.answer(asked, raise: false);
    await expectLater(declined, throwsA(isA<DownloadBudgetFull>()));
    expect(c.read(settingsProvider).downloads.budgetBytes, 250);

    final raised = budget.hold(item(3), 100, LibraryOrigin.manual);
    await pumpEventQueue();
    requests.answer(c.read(budgetRequestsProvider).single, raise: true);
    await raised;
    expect(
      c.read(settingsProvider).downloads.budgetBytes,
      DownloadBudget.raiseStep,
    );
  });

  test('a cancelled download withdraws its budget question', () async {
    final c = container([entry(1), entry(2)], budget: 250);
    final budget = c.read(downloadBudgetProvider);
    final cancel = CancelToken();

    final held = budget.hold(
      item(3),
      100,
      LibraryOrigin.manual,
      cancel: cancel,
    );
    await pumpEventQueue();
    expect(c.read(budgetRequestsProvider), hasLength(1));
    cancel.cancel('Season cancelled');
    await expectLater(
      held,
      throwsA(isA<DioException>().having(CancelToken.isCancel, 'cancel', true)),
    );
    expect(c.read(budgetRequestsProvider), isEmpty);
    expect(c.read(settingsProvider).downloads.budgetBytes, 250);

    // Holds queued behind it are not stuck waiting on the viewer.
    await budget.hold(item(4), 50, LibraryOrigin.manual);
  });

  test('a cancelled hold waiting its turn neither deletes nor holds', () async {
    final c = container(
      [entry(1), entry(2, origin: LibraryOrigin.series)],
      history: [watched(2)],
      budget: 250,
    );
    final budget = c.read(downloadBudgetProvider);
    final requests = c.read(budgetRequestsProvider.notifier);
    final asking = budget.hold(item(3), 300, LibraryOrigin.manual);
    await pumpEventQueue();
    final cancel = CancelToken();
    final queued = budget.hold(
      item(4),
      100,
      LibraryOrigin.series,
      cancel: cancel,
    );
    cancel.cancel('Season cancelled');
    requests.answer(c.read(budgetRequestsProvider).single, raise: false);
    await expectLater(asking, throwsA(isA<DownloadBudgetFull>()));
    await expectLater(queued, throwsA(isA<DioException>()));
    expect(ids(c), ['tt1', 'tt2'], reason: 'nothing deleted for it');
    expect((await budget.usage()).used, 200, reason: 'no room held');
  });

  test('raising never lowers a budget raised meanwhile', () async {
    final c = container([entry(1), entry(2)], budget: 250);
    final raised = c
        .read(downloadBudgetProvider)
        .hold(item(3), 100, LibraryOrigin.manual);
    await pumpEventQueue();
    final asked = c.read(budgetRequestsProvider).single;
    final bigger = DownloadBudget.raiseStep * 4;
    await c
        .read(settingsProvider.notifier)
        .update(
          (s) =>
              s.copyWith(downloads: s.downloads.copyWith(budgetBytes: bigger)),
        );
    c.read(budgetRequestsProvider.notifier).answer(asked, raise: true);
    await raised;
    expect(c.read(settingsProvider).downloads.budgetBytes, bigger);
  });

  test('a withdrawn question ignores a late answer', () async {
    final c = container([entry(1), entry(2)], budget: 250);
    final cancel = CancelToken();
    final held = c
        .read(downloadBudgetProvider)
        .hold(item(3), 100, LibraryOrigin.manual, cancel: cancel);
    await pumpEventQueue();
    final asked = c.read(budgetRequestsProvider).single;
    cancel.cancel();
    await expectLater(held, throwsA(isA<DioException>()));
    final requests = c.read(budgetRequestsProvider.notifier);
    expect(requests.pending(asked), false);
    requests.answer(asked, raise: true);
    expect(c.read(settingsProvider).downloads.budgetBytes, 250);
  });

  test('lowering the budget deletes what may go to fit it', () async {
    final c = container(
      [
        entry(1),
        entry(2, origin: LibraryOrigin.smart),
        entry(3, origin: LibraryOrigin.series),
      ],
      history: [watched(3)],
    );
    await c.read(downloadBudgetProvider).trim();
    expect(ids(c), hasLength(3));
    await c
        .read(settingsProvider.notifier)
        .update(
          (s) => s.copyWith(downloads: s.downloads.copyWith(budgetBytes: 100)),
        );
    await pumpEventQueue();
    await c.read(downloadBudgetProvider).trim();
    expect(ids(c), ['tt1'], reason: 'watched first, then unwatched picks');
  });

  test('automatic downloads are not held up by an open question', () async {
    final c = container([entry(1), entry(2)], budget: 250);
    final budget = c.read(downloadBudgetProvider);
    final asking = budget.hold(item(3), 100, LibraryOrigin.manual);
    await pumpEventQueue();
    expect(c.read(budgetRequestsProvider), hasLength(1));
    await budget
        .hold(item(4), 40, LibraryOrigin.series)
        .timeout(const Duration(seconds: 2));
    await expectLater(
      budget
          .hold(item(5), 40, LibraryOrigin.smart)
          .timeout(const Duration(seconds: 2)),
      throwsA(isA<DownloadBudgetFull>()),
    );
    final requests = c.read(budgetRequestsProvider.notifier);
    requests.answer(c.read(budgetRequestsProvider).single, raise: false);
    await expectLater(asking, throwsA(isA<DownloadBudgetFull>()));
  });

  test('an eviction leaves an entry that changed hands meanwhile', () async {
    final c = container([entry(1, origin: LibraryOrigin.smart)]);
    final library = c.read(libraryProvider.notifier);
    final chosen = c.read(libraryProvider).single;
    await library.update(chosen.owned(LibraryOrigin.manual));
    await library.removeEntries([chosen], still: (now) => now.automatic);
    expect(ids(c), ['tt1']);
    expect(c.read(libraryProvider).single.origin, LibraryOrigin.manual);
  });
}
