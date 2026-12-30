import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/downloads/manager.dart';
import 'package:sentorr/downloads/models.dart';
import 'package:sentorr/following/auto_downloads.dart';
import 'package:sentorr/library/models.dart';
import 'package:sentorr/library/notifier.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/shared/persistence/json_file_store.dart';

import '../support/fake_imdb.dart';
import '../support/fake_library.dart';
import '../support/fake_queue.dart';
import '../support/fake_torrents.dart';

void main() {
  late Directory root;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('sentorr-skips-');
  });
  tearDown(() => root.delete(recursive: true));

  AutoDownloadSkips skips() =>
      AutoDownloadSkips(() => JsonFileStore(File('${root.path}/skips.json')));

  test('a skip outlives a restart until it is taken back', () async {
    await skips().add('tt1');
    final next = skips();
    await next.load();
    expect(next.contains('tt1'), isTrue);
    await next.remove('tt1');
    final last = skips();
    await last.load();
    expect(last.contains('tt1'), isFalse);
  });

  test('one added before the saved ones load joins them', () async {
    await skips().add('tt1');
    final next = skips();
    await next.add('tt2');
    expect(next.contains('tt1'), isTrue);
    final last = skips();
    await last.load();
    expect((last.contains('tt1'), last.contains('tt2')), (true, true));
  });

  test('a choice goes once its episode downloads some other way', () async {
    final queue = FakeQueue(root);
    final c = ProviderContainer(
      overrides: [
        ...libraryOverrides(),
        downloadQueueProvider.overrideWithValue(queue),
        downloadsProvider.overrideWith((ref) => Stream.value(queue.items)),
        autoDownloadSkipsStoreProvider.overrideWithValue(
          JsonFileStore(File('${root.path}/skips.json')),
        ),
      ],
    );
    addTearDown(c.dispose);
    final item = PlaybackItem(title: fakeTitle(1));
    c
        .read(autoDownloadReviewsProvider.notifier)
        .add(AutoDownloadReview(item, 'No exact match'));
    expect(c.read(autoDownloadReviewsProvider), hasLength(1));
    queue.held = [
      DownloadItem(
        id: 'd1',
        job: TorrentDownloadJob(
          title: 'd1',
          magnet: Uri.parse('magnet:?xt=urn:btih:1'),
          destinationDirectory: root.path,
        ),
        status: DownloadStatus.queued,
      ),
    ];
    await c
        .read(libraryProvider.notifier)
        .add(
          LibraryEntry(
            item: item,
            downloadId: 'd1',
            release: fakeRelease(1),
            fileIndex: 0,
            path: '${root.path}/1.mkv',
            addedAt: DateTime(2026),
          ),
        );
    expect(c.read(autoDownloadReviewsProvider), isEmpty);
  });
}
