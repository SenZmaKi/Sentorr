import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/app/services.dart';
import 'package:sentorr/downloads/manager.dart';
import 'package:sentorr/downloads/models.dart';
import 'package:sentorr/following/auto_download_retries.dart';
import 'package:sentorr/following/auto_downloads.dart';
import 'package:sentorr/imdb/models.dart';
import 'package:sentorr/library/models.dart';
import 'package:sentorr/library/notifier.dart';
import 'package:sentorr/library/planner.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/settings/models.dart';

import '../support/fake_following.dart';
import '../support/fake_imdb.dart';
import '../support/fake_library.dart';
import '../support/fake_lists.dart';
import '../support/fake_planner.dart';
import '../support/fake_torrents.dart';

final _series = fakeTitle(2, series: true);
final _aired = DateTime.now().subtract(const Duration(days: 30));

final _imdb = FakeImdbRepository(
  trending: [_series],
  seasons: {
    'tt2': [1],
  },
  episodes: {
    'tt2/1': [
      for (final n in [1, 2])
        ImdbEpisode(
          title: ImdbTitle(id: 'tt91$n', title: 'Episode $n'),
          seasonNumber: 1,
          episodeNumber: n,
          releaseDate: ImdbDate(
            year: _aired.year,
            month: _aired.month,
            day: _aired.day,
          ),
        ),
    ],
  },
);

final _entry = LibraryEntry(
  item: PlaybackItem(
    title: ImdbTitle(id: 'tt912', title: 'Episode 2'),
    series: _series,
    season: 1,
    episode: 2,
  ),
  downloadId: 'd2',
  release: fakeRelease(2),
  fileIndex: 0,
  path: '/nowhere/2.mkv',
  addedAt: DateTime(2026),
  origin: LibraryOrigin.series,
);

DownloadItem _download(DownloadStatus status) => DownloadItem(
  id: 'd2',
  job: TorrentDownloadJob(
    title: 'd2',
    magnet: Uri.parse('magnet:?xt=urn:btih:d2'),
    destinationDirectory: '/nowhere',
  ),
  status: status,
  error: status == DownloadStatus.failed ? 'No peers' : null,
);

void main() {
  test('a failed episode download is queued again', () async {
    final planner = FakePlanner();
    final c = ProviderContainer(
      overrides: [
        imdbRepositoryProvider.overrideWithValue(_imdb),
        initialSettingsProvider.overrideWithValue(const AppSettings()),
        ...watchingOverrides([_series]),
        ...followedSeriesOverrides([
          following(_series, episode: 1).copyWith(autoDownload: true),
        ]),
        ...libraryOverrides([_entry]),
        downloadPlannerProvider.overrideWithValue(planner),
        downloadsProvider.overrideWith(
          (ref) => Stream.value([_download(DownloadStatus.failed)]),
        ),
        downloadsDirectoryProvider.overrideWithValue(Directory.systemTemp.path),
      ],
    );
    addTearDown(c.dispose);
    c.listen(downloadsProvider, (_, _) {});
    await c.read(downloadsProvider.future);
    await c.read(autoDownloadsProvider).check('tt2');
    expect(planner.planned, ['tt912']);
  });

  test('a failure waits longer each time before it is retried', () {
    var now = DateTime(2026);
    final retries = AutoDownloadRetries((_) {}, now: () => now);
    addTearDown(retries.dispose);
    final failed = _download(DownloadStatus.failed);
    void report(DownloadStatus status) =>
        retries.observe([_entry], {'d2': _download(status)});

    report(DownloadStatus.failed);
    expect(retries.due(_entry, failed), isFalse);
    // The same failure seen again counts once.
    report(DownloadStatus.failed);
    now = now.add(const Duration(minutes: 30));
    expect(retries.due(_entry, failed), isTrue);

    // The retry reused the download and failed again: twice the wait.
    report(DownloadStatus.downloading);
    report(DownloadStatus.failed);
    now = now.add(const Duration(minutes: 59));
    expect(retries.due(_entry, failed), isFalse);
    now = now.add(const Duration(minutes: 1));
    expect(retries.due(_entry, failed), isTrue);

    // A cancelled download is the viewer's doing; it is not retried.
    expect(retries.due(_entry, _download(DownloadStatus.cancelled)), isFalse);
  });
}
