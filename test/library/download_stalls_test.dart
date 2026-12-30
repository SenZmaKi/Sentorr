import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/app/services.dart';
import 'package:sentorr/downloads/manager.dart';
import 'package:sentorr/downloads/models.dart';
import 'package:sentorr/downloads/queue.dart';
import 'package:sentorr/downloads/torrents.dart';
import 'package:sentorr/imdb/models.dart';
import 'package:sentorr/library/download_stalls.dart';
import 'package:sentorr/library/models.dart';
import 'package:sentorr/library/torrent_changes.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/settings/models.dart';
import 'package:sentorr/shared/net/online.dart';
import 'package:torrent_stream/torrent_stream.dart';

import '../support/fake_library.dart';
import '../support/fake_search.dart';
import '../support/fake_torrents.dart';

class _Torrents implements DownloadTorrents {
  @override
  List<TorrentSnapshot> get torrents => const [];
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Queue implements DownloadQueue {
  @override
  List<DownloadItem> items = [];
  @override
  final DownloadTorrents torrents = _Torrents();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  var time = DateTime(2026);
  var online = true, replaces = false;
  late _Queue queue;
  late List<Set<String>> asked;
  late DownloadStalls stalls;
  Future<void> Function()? during;
  final entry = LibraryEntry(
    item: PlaybackItem(
      title: ImdbTitle(id: 'tt1', title: 'Film'),
    ),
    downloadId: 'd1',
    release: fakeRelease(1),
    fileIndex: 0,
    path: '/downloads/Film/Film.mkv',
    addedAt: DateTime(2026),
  );

  void download({
    int done = 0,
    double speed = 0,
    DownloadStatus status = DownloadStatus.downloading,
  }) => queue.items = [
    DownloadItem(
      id: 'd1',
      job: TorrentDownloadJob(
        title: 'Film',
        destinationDirectory: '/',
        magnet: Uri.parse('magnet:?xt=urn:btih:1'),
      ),
      status: status,
      files: [DownloadFileProgress(0, 'Film.mkv', 1000, done)],
      downloadBytesPerSecond: speed,
    ),
  ];

  /// Checks as often as the app does for [span].
  Future<void> pass(Duration span) async {
    for (var t = Duration.zero; t < span; t += DownloadStalls.interval) {
      time = time.add(DownloadStalls.interval);
      await stalls.check();
    }
  }

  late ProviderContainer container;
  late Future<void> changing;

  setUp(() {
    time = DateTime(2026);
    online = true;
    replaces = false;
    during = null;
    queue = _Queue();
    asked = [];
    container = ProviderContainer(
      overrides: [
        changeTorrentProvider.overrideWithValue(
          (entry, torrent, {required cancel, onCommit}) => changing,
        ),
        downloadQueueProvider.overrideWithValue(queue),
        internetProbeProvider.overrideWithValue(() async => online),
        initialSettingsProvider.overrideWithValue(const AppSettings()),
        downloadStallsProvider.overrideWith(
          (ref) => DownloadStalls(ref, now: () => time),
        ),
        replaceStalledProvider.overrideWithValue((
          entry, {
          required tried,
          required stalled,
        }) async {
          expect(stalled(), isTrue);
          asked.add(tried);
          await during?.call();
          return replaces;
        }),
        ...libraryOverrides([entry]),
      ],
    );
    addTearDown(container.dispose);
    stalls = container.read(downloadStallsProvider);
    download();
  });

  test('a silent download is replaced, then left alone for a while', () async {
    await pass(const Duration(minutes: 2));
    expect(asked, isEmpty);
    await pass(const Duration(minutes: 5));
    expect(asked, hasLength(1));
    await pass(DownloadStalls.restFor);
    expect(asked, hasLength(2));
    expect(identical(asked.first, asked.last), isTrue);
  });

  test('progress, however slow, is not a stall', () async {
    for (var i = 0; i < 10; i++) {
      download(done: i);
      await pass(const Duration(minutes: 2));
    }
    download(speed: 5);
    await pass(const Duration(minutes: 10));
    expect(asked, isEmpty);
  });

  test('downloads under way, paused or queued stay on their torrent', () async {
    download(done: 500);
    await pass(const Duration(minutes: 10));
    download(status: DownloadStatus.paused);
    await pass(const Duration(minutes: 10));
    download(status: DownloadStatus.queued);
    await pass(const Duration(minutes: 10));
    expect(asked, isEmpty);
  });

  test("one the viewer is moving to another torrent is left alone", () async {
    final change = Completer<void>();
    changing = change.future;
    final moving = container
        .read(torrentChangesProvider.notifier)
        .change(entry, fakeCandidate(fakeRelease(2)));
    await pass(const Duration(minutes: 5));
    expect(asked, isEmpty);
    change.complete();
    await moving;
    await pass(const Duration(minutes: 5));
    expect(asked, hasLength(1));
  });

  test('being offline or asleep is not the torrent\'s fault', () async {
    online = false;
    await pass(const Duration(minutes: 10));
    expect(asked, isEmpty);
    online = true;
    stalls.dispose();
  });

  test('an outage starts the wait over once the connection is back', () async {
    await pass(const Duration(minutes: 1));
    online = false;
    await pass(const Duration(minutes: 1));
    online = true;
    await pass(const Duration(minutes: 2, seconds: 30));
    expect(asked, isEmpty);
    await pass(const Duration(minutes: 1));
    expect(asked, hasLength(1));
  });

  for (final recovers in [false, true]) {
    test('torrents tried in an outage ${recovers ? 'since over ' : ''}'
        'get another chance', () async {
      during = () async {
        asked.last.add('tried offline');
        online = false;
        await pass(DownloadStalls.interval);
        online = recovers;
      };
      await pass(const Duration(minutes: 3, seconds: 30));
      expect(asked, hasLength(1));
      expect(asked.single, isEmpty);
      during = null;
      online = true;
      await pass(const Duration(minutes: 4));
      expect(asked, hasLength(2));
    });
  }

  test('waking after a sleep starts the wait over', () async {
    await stalls.check();
    time = time.add(const Duration(hours: 8));
    await stalls.check();
    await pass(const Duration(minutes: 2));
    expect(asked, isEmpty);
  });
}
