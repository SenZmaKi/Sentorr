import 'package:sentorr/downloads/models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/settings/models.dart';
import 'package:sentorr/torrents/models.dart';

void main() {
  test('the network defaults to uTP, discovery and no limits', () {
    const n = NetworkSettings();
    expect(n.utp, isTrue);
    expect(n.dht && n.lsd && n.upnp && n.natPmp, isTrue);
    expect(n.downloadLimitBytesPerSecond, 0);
    expect(n.uploadLimitBytesPerSecond, 0);
  });

  test('limits saved with streaming move to the network', () {
    final settings = AppSettings.fromJson({
      'streaming': {'utp': false, 'downloadLimitBytesPerSecond': 5000},
    });
    expect(settings.network.utp, isFalse);
    expect(settings.network.downloadLimitBytesPerSecond, 5000);
  });

  test('downloads and following settings survive a round trip', () {
    final settings = AppSettings.fromJson(
      const AppSettings(
        downloads: DownloadPreferences(
          directory: '/media',
          maxActive: 4,
          pauseWhileStreaming: false,
          seeding: SeedingMode.limited,
          seedRatio: 2,
        ),
        following: FollowingSettings(
          autoDownload: AutoDownload.all,
          keepEpisodes: 3,
        ),
      ).toJson(),
    );
    final d = settings.downloads;
    expect(d.directory, '/media');
    expect(d.maxActive, 4);
    expect(d.pauseWhileStreaming, isFalse);
    expect(d.queue.seedingMode, SeedingMode.limited);
    expect(d.queue.seedRatio, 2);
    expect(settings.following.autoDownload, AutoDownload.all);
    expect(settings.following.keepEpisodes, 3);
    expect(settings.following.downloads(null), isTrue);
    expect(settings.following.downloads(false), isFalse);
    expect(const FollowingSettings().downloads(null), isFalse);
    expect(
      const FollowingSettings(autoDownload: AutoDownload.off).downloads(true),
      isFalse,
    );
  });

  test('settings survive a round trip and fall back on bad values', () {
    final settings = AppSettings.fromJson(
      const AppSettings(
        torrents: TorrentSettings(autoActionDelaySeconds: 9, minimumSeeders: 5),
        sources: SourceSettings(disabled: {TorrentSourceId.bitsearch}),
        streaming: StreamingSettings(torrentBudgetBytes: 0),
        network: NetworkSettings(utp: false),
      ).toJson(),
    );
    expect(settings.torrents.autoActionDelaySeconds, 9);
    expect(settings.torrents.minimumSeeders, 5);
    expect(settings.sources.enabled(TorrentSourceId.bitsearch), isFalse);
    expect(settings.streaming.torrentBudgetBytes, 0);
    expect(settings.network.utp, isFalse);
    final bad = AppSettings.fromJson({
      'torrents': {'autoActionDelaySeconds': 999},
      'sources': {
        'disabled': ['gone', 'yts'],
      },
      'streaming': {'readAheadBytes': -1, 'torrentDirectory': ''},
    });
    expect(bad.torrents.autoActionDelaySeconds, 4);
    expect(bad.sources.disabled, {TorrentSourceId.yts});
    expect(bad.streaming.torrentDirectory, isNull);
    final older = AppSettings.fromJson({
      'torrents': {'autoPlayDelaySeconds': 7},
    });
    expect(older.torrents.autoActionDelaySeconds, 7);
  });
}
