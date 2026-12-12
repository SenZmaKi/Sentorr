import 'package:flutter/material.dart' show ThemeMode;
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/settings/models.dart';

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
      window: WindowPreferences(closeToTray: true, discordPresence: false),
      imageCacheMaxBytes: 0,
      smart: SmartDownloadSettings(enabled: true, targetMinutes: 60),
      backup: BackupSettings(intervalMinutes: 15),
      updates: UpdateSettings(automaticallyDownload: false),
      following: FollowingSettings(
        autoDownload: AutoDownload.all,
        keepEpisodes: 3,
      ),
      notifications: NotificationSettings(newEpisodes: false),
      downloads: DownloadPreferences(directory: '/d', seedRatio: 1.5),
      network: NetworkSettings(maxConnections: 50, networkInterface: 'wg0'),
      streaming: StreamingSettings(
        torrentDirectory: '/t',
        torrentBudgetBytes: 0,
      ),
      torrents: TorrentSettings(preferredResolution: 720, languages: {'en'}),
    );
    final json = settings.toJson();
    expect(AppSettings.fromJson(json).toJson().toString(), json.toString());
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
