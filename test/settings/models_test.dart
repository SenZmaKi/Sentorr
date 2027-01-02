import 'package:flutter/material.dart' show ThemeMode;
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/settings/models.dart';
import 'package:sentorr/settings/playback_preferences.dart';
import 'package:sentorr/shared/net/cache_tiers.dart';
import 'package:sentorr/torrents/models.dart';

void main() {
  test('malformed per-title playback choices do not fail the file', () {
    final settings = AppSettings.fromJson({
      'themeMode': 'dark',
      'streaming': {
        'playback': {
          'volume': 40,
          'items': {
            'tt1': {
              'audio': {'id': 3, 'title': 'English'},
              'subtitle': {'id': '2', 'language': 7},
              'captionsEnabled': 'yes',
            },
            'tt2': {
              'audio': {'id': '1', 'title': 'Commentary', 'language': 'en'},
              'captionsEnabled': true,
            },
          },
        },
      },
    });
    expect(settings.themeMode, ThemeMode.dark);
    final playback = settings.streaming.playback;
    expect(playback.volume, 40);
    final broken = playback.items['tt1']!;
    expect(broken.audio, isNull);
    expect(broken.subtitle!.id, '2');
    expect(broken.subtitle!.language, isNull);
    expect(broken.captionsEnabled, isNull);
    final valid = playback.items['tt2']!;
    expect(valid.audio!.title, 'Commentary');
    expect(valid.captionsEnabled, isTrue);
  });

  test('every section round-trips through JSON', () {
    const settings = AppSettings(
      themeMode: ThemeMode.light,
      window: WindowPreferences(
        alwaysOnTop: true,
        startMaximized: true,
        startFullScreen: true,
        launchAtStartup: true,
        closeToTray: true,
        discordPresence: false,
      ),
      imageCacheMaxBytes: 0,
      cache: CacheSettings(
        ttlMinutes: {CacheTier.catalogue: 23},
        maxBytes: 123456,
      ),
      sources: SourceSettings(disabled: {TorrentSourceId.yts}),
      skip: SkipSettings(
        order: [
          SkipSource.video,
          SkipSource.audio,
          SkipSource.introDb,
          SkipSource.chapters,
          SkipSource.theIntroDb,
        ],
        disabled: {SkipSource.introDb},
        autoSkipIntro: false,
        autoSkipRecap: true,
        autoSkipCredits: true,
        autoPlayNext: false,
        autoSkipDelaySeconds: 7,
      ),
      smart: SmartDownloadSettings(enabled: true, targetMinutes: 60),
      backup: BackupSettings(intervalMinutes: 15),
      updates: UpdateSettings(automaticallyDownload: false),
      following: FollowingSettings(
        autoDownload: AutoDownload.all,
        keepEpisodes: 3,
      ),
      notifications: NotificationSettings(
        enabled: false,
        newEpisodes: false,
        downloadsReady: false,
      ),
      downloads: DownloadPreferences(
        directory: '/d',
        maxActive: 4,
        pauseWhileStreaming: false,
        seedRatio: 1.5,
        seedMinutes: 50,
        maxSeeds: 3,
        reviewMatches: false,
        countDown: false,
        automaticOnMobileData: true,
        budgetBytes: 1073741824,
      ),
      network: NetworkSettings(
        maxConnections: 50,
        networkInterface: 'wg0',
        downloadLimitBytesPerSecond: 123,
        uploadLimitBytesPerSecond: 456,
        utp: false,
        dht: false,
        lsd: false,
        upnp: false,
        natPmp: false,
      ),
      streaming: StreamingSettings(
        torrentDirectory: '/t',
        pauseOnFocusLoss: true,
        captionsEnabled: true,
        subtitleLanguage: 'French',
        audioLanguage: 'Japanese',
        showRemainingTime: true,
        downloadAheadMinutes: 17,
        limitDownloadAhead: false,
        playbackResumeBufferSeconds: 4,
        playerForwardBufferMiB: 256,
        playerBackwardBufferMiB: 16,
        metadataTimeoutSeconds: 30,
        pieceTimeoutSeconds: 20,
        resumeRewindSeconds: 7,
        playback: PlaybackPreferences(
          volume: 37,
          speed: 1.25,
          items: {
            'tt1': ItemPlaybackPreferences(
              captionsEnabled: true,
              audio: TrackPreference('1', 'Original', 'jpn'),
              subtitle: TrackPreference('2', 'French', 'fra', file: true),
            ),
          },
        ),
        torrentBudgetBytes: 0,
      ),
      torrents: TorrentSettings(
        preferredResolution: 720,
        languages: {'en'},
        reviewExactMatches: false,
        countDownToPlay: false,
        autoActionDelaySeconds: 7,
        minimumSeeders: 9,
        includeBatchCandidates: false,
      ),
    );
    final json = settings.toJson();
    final restored = AppSettings.fromJson(json);
    expect(restored.toJson(), json);
    expect(restored.streaming.captionsEnabled, isTrue);
    expect(restored.streaming.playback.items['tt1']!.subtitle!.file, isTrue);
    expect(restored.cache.ttlMinutes(CacheTier.catalogue), 23);
    expect(restored.skip.order.first, SkipSource.video);
    expect(restored.sources.disabled, {TorrentSourceId.yts});
    expect(restored.network.downloadLimitBytesPerSecond, 123);
    expect(restored.downloads.maxActive, 4);
  });

  test('a file that is not settings reads as the defaults', () {
    expect(
      AppSettings.fromJson({'window': 3, 'streaming': [], 'smart': 'x'})
          .toJson()
          .toString(),
      const AppSettings().toJson().toString(),
    );
  });
}
