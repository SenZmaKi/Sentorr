import 'package:flutter/material.dart';

import 'backup_settings.dart';
import 'cache_settings.dart';
import 'download_settings.dart';
import 'following_settings.dart';
import 'json.dart';
import 'network_settings.dart';
import 'notification_settings.dart';
import 'skip_settings.dart';
import 'smart_download_settings.dart';
import 'streaming_settings.dart';
import 'torrent_settings.dart';
import 'update_settings.dart';

export 'backup_settings.dart';
export 'cache_settings.dart';
export 'download_settings.dart';
export 'following_settings.dart';
export 'network_settings.dart';
export 'notification_settings.dart';
export 'skip_settings.dart';
export 'smart_download_settings.dart';
export 'streaming_settings.dart';
export 'torrent_settings.dart';
export 'update_settings.dart';

class WindowPreferences {
  const WindowPreferences({
    this.alwaysOnTop = false,
    this.startMaximized = false,
    this.startFullScreen = false,
    this.launchAtStartup = false,
    this.startInTray = false,
    this.closeToTray = false,
    this.discordPresence = true,
  });
  final bool alwaysOnTop,
      startMaximized,
      startFullScreen,
      launchAtStartup,
      closeToTray;

  /// Launched at sign-in, stay in the tray without opening the window.
  final bool startInTray;

  /// Show what is playing on the Discord profile.
  final bool discordPresence;
  WindowPreferences copyWith({
    bool? alwaysOnTop,
    bool? startMaximized,
    bool? startFullScreen,
    bool? launchAtStartup,
    bool? startInTray,
    bool? closeToTray,
    bool? discordPresence,
  }) => WindowPreferences(
    alwaysOnTop: alwaysOnTop ?? this.alwaysOnTop,
    startMaximized: startMaximized ?? this.startMaximized,
    startFullScreen: startFullScreen ?? this.startFullScreen,
    launchAtStartup: launchAtStartup ?? this.launchAtStartup,
    startInTray: startInTray ?? this.startInTray,
    closeToTray: closeToTray ?? this.closeToTray,
    discordPresence: discordPresence ?? this.discordPresence,
  );

  factory WindowPreferences.fromJson(Map<String, dynamic> json) =>
      WindowPreferences(
        alwaysOnTop: json['alwaysOnTop'] == true,
        startMaximized: json['startMaximized'] == true,
        startFullScreen: json['startFullScreen'] == true,
        launchAtStartup: json['launchAtStartup'] == true,
        startInTray: json['startInTray'] == true,
        closeToTray: json['closeToTray'] == true,
        discordPresence: json['discordPresence'] != false,
      );
  Map<String, dynamic> toJson() => {
    'alwaysOnTop': alwaysOnTop,
    'startMaximized': startMaximized,
    'startFullScreen': startFullScreen,
    'launchAtStartup': launchAtStartup,
    'startInTray': startInTray,
    'closeToTray': closeToTray,
    'discordPresence': discordPresence,
  };
}

class AppSettings {
  const AppSettings({
    this.themeMode = ThemeMode.system,
    this.launchIntro = true,
    this.window = const WindowPreferences(),
    this.imageCacheMaxBytes = defaultImageCacheMaxBytes,
    this.cache = const CacheSettings(),
    this.torrents = const TorrentSettings(),
    this.sources = const SourceSettings(),
    this.streaming = const StreamingSettings(),
    this.skip = const SkipSettings(),
    this.notifications = const NotificationSettings(),
    this.downloads = const DownloadPreferences(),
    this.network = const NetworkSettings(),
    this.following = const FollowingSettings(),
    this.smart = const SmartDownloadSettings(),
    this.updates = const UpdateSettings(),
    this.backup = const BackupSettings(),
  });

  static const defaultImageCacheMaxBytes = 100 * 1024 * 1024;

  final ThemeMode themeMode;

  /// Open with the animated logo and its sound, on a television.
  final bool launchIntro;
  final WindowPreferences window;

  /// Zero means unlimited.
  final int imageCacheMaxBytes;
  final CacheSettings cache;
  final TorrentSettings torrents;
  final SourceSettings sources;
  final StreamingSettings streaming;
  final SkipSettings skip;
  final NotificationSettings notifications;
  final DownloadPreferences downloads;
  final NetworkSettings network;
  final FollowingSettings following;
  final SmartDownloadSettings smart;
  final UpdateSettings updates;
  final BackupSettings backup;

  AppSettings copyWith({
    ThemeMode? themeMode,
    bool? launchIntro,
    WindowPreferences? window,
    int? imageCacheMaxBytes,
    CacheSettings? cache,
    TorrentSettings? torrents,
    SourceSettings? sources,
    StreamingSettings? streaming,
    SkipSettings? skip,
    NotificationSettings? notifications,
    DownloadPreferences? downloads,
    NetworkSettings? network,
    FollowingSettings? following,
    SmartDownloadSettings? smart,
    UpdateSettings? updates,
    BackupSettings? backup,
  }) => AppSettings(
    themeMode: themeMode ?? this.themeMode,
    launchIntro: launchIntro ?? this.launchIntro,
    window: window ?? this.window,
    imageCacheMaxBytes: imageCacheMaxBytes ?? this.imageCacheMaxBytes,
    cache: cache ?? this.cache,
    torrents: torrents ?? this.torrents,
    sources: sources ?? this.sources,
    streaming: streaming ?? this.streaming,
    skip: skip ?? this.skip,
    notifications: notifications ?? this.notifications,
    downloads: downloads ?? this.downloads,
    network: network ?? this.network,
    following: following ?? this.following,
    smart: smart ?? this.smart,
    updates: updates ?? this.updates,
    backup: backup ?? this.backup,
  );

  factory AppSettings.fromJson(Map<String, dynamic> json) => AppSettings(
    themeMode: jsonEnum(ThemeMode.values, json['themeMode'], ThemeMode.system),
    launchIntro: json['launchIntro'] != false,
    window: WindowPreferences.fromJson(jsonObject(json['window'])),
    imageCacheMaxBytes: jsonInt(
      json['imageCacheMaxBytes'],
      defaultImageCacheMaxBytes,
    ),
    cache: CacheSettings.fromJson(jsonObject(json['cache'])),
    torrents: TorrentSettings.fromJson(jsonObject(json['torrents'])),
    sources: SourceSettings.fromJson(jsonObject(json['sources'])),
    streaming: StreamingSettings.fromJson(jsonObject(json['streaming'])),
    skip: SkipSettings.fromJson(jsonObject(json['skip'])),
    notifications: NotificationSettings.fromJson(
      jsonObject(json['notifications']),
    ),
    downloads: DownloadPreferences.fromJson(jsonObject(json['downloads'])),
    network: NetworkSettings.fromJson(
      jsonObject(json['network']),
      legacy: jsonObject(json['streaming']),
    ),
    following: FollowingSettings.fromJson(jsonObject(json['following'])),
    smart: SmartDownloadSettings.fromJson(jsonObject(json['smart'])),
    updates: UpdateSettings.fromJson(jsonObject(json['updates'])),
    backup: BackupSettings.fromJson(jsonObject(json['backup'])),
  );

  Map<String, dynamic> toJson() => {
    'version': 1,
    'themeMode': themeMode.name,
    'launchIntro': launchIntro,
    'window': window.toJson(),
    'imageCacheMaxBytes': imageCacheMaxBytes,
    'cache': cache.toJson(),
    'torrents': torrents.toJson(),
    'sources': sources.toJson(),
    'streaming': streaming.toJson(),
    'skip': skip.toJson(),
    'notifications': notifications.toJson(),
    'downloads': downloads.toJson(),
    'network': network.toJson(),
    'following': following.toJson(),
    'smart': smart.toJson(),
    'updates': updates.toJson(),
    'backup': backup.toJson(),
  };
}
