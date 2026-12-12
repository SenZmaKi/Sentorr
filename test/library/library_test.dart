import 'dart:typed_data';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sentorr/downloads/models.dart';
import 'package:sentorr/imdb/models.dart';
import 'package:sentorr/library/layout.dart';
import 'package:sentorr/library/models.dart';
import 'package:sentorr/library/notifier.dart';
import 'package:sentorr/library/planner.dart';
import 'package:sentorr/player/models.dart';

import '../support/fake_imdb.dart';
import '../support/fake_torrents.dart';

PlaybackItem episode({int season = 1, int number = 3}) => PlaybackItem(
  title: ImdbTitle(id: 'tt90', title: 'The Pilot'),
  series: ImdbTitle(id: 'tt9', title: 'Show: Reborn?', releaseYear: 2019),
  season: season,
  episode: number,
);

LibraryEntry entry(PlaybackItem item) => LibraryEntry(
  item: item,
  downloadId: 'd1',
  release: fakeRelease(1, name: 'Show S01E03 1080p', pack: true),
  fileIndex: 2,
  path: '/downloads/Show Reborn (2019)/Season 01/Show Reborn S01E03.mkv',
  addedAt: DateTime(2026, 10, 2),
  origin: LibraryOrigin.series,
);

void main() {
  test(
    'saved metadata downloads retain tracker discovery without a magnet',
    () {
      final job = TorrentDownloadJob(
        title: 'Movie',
        destinationDirectory: '/downloads',
        torrentData: Uint8List.fromList('d4:infodee'.codeUnits),
        trackers: [Uri.parse('https://tracker.test/announce')],
      );
      final restored = TorrentDownloadJob.fromJson(job.toJson());
      expect(restored.magnet, isNull);
      expect(restored.torrentData, job.torrentData);
      expect(restored.trackers, job.trackers);
    },
  );
  test(
    'release metadata URLs survive persistence and old records remain readable',
    () {
      final json = releaseToJson(fakeRelease(1));
      json['torrentUrls'] = ['https://provider.test/movie.torrent'];
      final release = releaseFromJson(json)!;
      expect(releaseToJson(release)['torrentUrls'], json['torrentUrls']);
      json.remove('torrentUrls');
      expect(releaseFromJson(json)!.torrentUrls, isEmpty);
    },
  );
  test('movies get a titled folder and episodes a season folder', () {
    final movie = layoutFor(
      PlaybackItem(title: fakeTitle(1, year: 2024)),
      '/d',
      'Release.2024.1080p/Title.1.2024.MKV',
    );
    expect(movie.directory, p.join('/d', 'Title 1 (2024)'));
    expect(movie.name, 'Title 1 (2024).mkv');
    final show = layoutFor(episode(season: 2, number: 11), '/d', 'x.mp4');
    expect(show.directory, p.join('/d', 'Show Reborn (2019)'));
    expect(show.name, p.join('Season 02', 'Show Reborn S02E11.mp4'));
  });

  test('names drop characters file systems reject', () {
    expect(safeName('A/B\\C:D*E?"F<G>H|I'), 'A B C D E F G H I');
    expect(safeName('Trailing... '), 'Trailing');
    expect(safeName('***'), 'Untitled');
    expect(safeName('x' * 300).length, 120);
    expect(safeName('${'x' * 119}. tail'), 'x' * 119);
    expect(safeName('CON'), '_CON');
    expect(safeName('nul.txt'), '_nul.txt');
    expect(safeName('Con (2020)'), 'Con (2020)');
  });

  test('entries survive a save and load', () {
    final saved = LibraryEntry.fromJson(entry(episode()).toJson())!;
    expect(saved.id, 'tt90');
    expect(saved.item.series!.title, 'Show: Reborn?');
    expect(saved.item.season, 1);
    expect(saved.item.episode, 3);
    expect(saved.release.infoHash, fakeRelease(1).infoHash);
    expect(saved.release.isSeasonPack, true);
    expect(saved.fileIndex, 2);
    expect(saved.automatic, true);
    expect(LibraryEntry.fromJson({'title': 'nope'}), isNull);
  });

  test('a wrongly typed record is skipped instead of failing the load', () {
    final good = entry(episode()).toJson();
    for (final bad in [
      {...good, 'season': '1'},
      {...good, 'addedAt': 5},
      {...good, 'reason': 3},
      {...good, 'verifiedAt': true},
      {
        ...good,
        'title': {'id': 'tt90', 'title': 'x', 'releaseYear': '2019'},
      },
    ]) {
      expect(() => LibraryEntry.fromJson(bad), returnsNormally);
    }
    expect(LibraryEntry.fromJson({...good, 'season': '1'})!.item.season, null);
  });

  test("a paired device's malformed release never throws", () {
    final json = releaseToJson(fakeRelease(1));
    final release = releaseFromJson({
      ...json,
      'torrentUrls': 'not a list',
      'seeders': '9',
      'size': 1.5,
      'resolution': '1080',
      'uploadedAt': 7,
    })!;
    expect(release.torrentUrls, isEmpty);
    expect(
      (release.seeders, release.sizeBytes, release.resolution),
      (0, 0, null),
    );
    expect(() => releaseFromJson({...json, 'magnet': 5}), returnsNormally);
  });

  test('download status maps onto offline state', () async {
    final root = await Directory.systemTemp.createTemp('sentorr-offline-');
    addTearDown(() => root.delete(recursive: true));
    final file = await File('${root.path}/episode.mkv')
        .writeAsString('fixture');
    final e = LibraryEntry.fromJson({
      ...entry(episode()).toJson(),
      'path': file.path,
    })!;
    DownloadItem at(DownloadStatus s, {int done = 50}) => DownloadItem(
      id: 'd1',
      job: TorrentDownloadJob(
        title: 'x',
        magnet: Uri.parse('magnet:?xt=urn:btih:1'),
        destinationDirectory: '/d',
      ),
      status: s,
      files: [DownloadFileProgress(2, 'x.mkv', 100, done)],
    );
    expect(offlineStateOf(e, at(DownloadStatus.completed)), isA<Downloaded>());
    expect(offlineStateOf(e, at(DownloadStatus.seeding)), isA<Downloaded>());
    expect(offlineStateOf(e, at(DownloadStatus.failed)), isA<DownloadFailed>());
    for (final status in [
      DownloadStatus.queued,
      DownloadStatus.preparing,
      DownloadStatus.paused,
      DownloadStatus.failed,
    ]) {
      // All bytes arrived but were never hash-checked, e.g. a failed check.
      expect(
        offlineStateOf(e, at(status, done: 100)),
        isNot(isA<Downloaded>()),
      );
      expect(
        offlineStateOf(
          e,
          at(status).copyWith(seedingStartedAt: DateTime(2026)),
        ),
        isA<Downloaded>(),
      );
    }
    final moving = offlineStateOf(e, at(DownloadStatus.downloading));
    expect(moving, isA<Downloading>());
    expect((moving as Downloading).progress, .5);
    expect(
      (offlineStateOf(e, at(DownloadStatus.paused)) as Downloading).status,
      OfflineProgress.paused,
    );
    await file.delete();
    // Cleared from download history with its file gone.
    expect(offlineStateOf(e, null), isA<DownloadFailed>());
  });

  test('a pack joins the folder its active download already uses', () {
    final active = entry(episode());
    DownloadItem download(DownloadStatus status) => DownloadItem(
      id: active.downloadId,
      status: status,
      job: TorrentDownloadJob(
        title: 'pack',
        magnet: Uri.parse('magnet:?xt=urn:btih:x'),
        destinationDirectory: active.saveDirectory,
      ),
    );
    String rootFor(DownloadStatus status) => saveRootFor(
      fakeRelease(1, pack: true),
      root: '/new',
      library: [active],
      downloads: [download(status)],
    );
    expect(rootFor(DownloadStatus.downloading), '/downloads');
    expect(rootFor(DownloadStatus.completed), '/new');
  });
}
