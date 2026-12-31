import 'package:flutter/material.dart';

import '../../../discord/presence.dart';
import '../../shared/window_manager.dart';
import 'sections/appearance_section.dart';
import 'sections/auto_download_group.dart';
import 'sections/backup_section.dart';
import 'sections/buffering_group.dart';
import 'sections/cache_freshness_group.dart';
import 'sections/cache_group.dart';
import 'sections/choosing_section.dart';
import 'sections/devices_section.dart';
import 'sections/discord_group.dart';
import 'sections/download_space_group.dart';
import 'sections/downloads_group.dart';
import 'sections/finding_peers_group.dart';
import 'sections/notifications_section.dart';
import 'sections/picture_group.dart';
import 'sections/playback_group.dart';
import 'sections/reset_settings.dart';
import 'sections/sharing_group.dart';
import 'sections/skip_group.dart';
import 'sections/smart_download_group.dart';
import 'sections/sound_group.dart';
import 'sections/sources_section.dart';
import 'sections/speed_group.dart';
import 'sections/streaming_scope.dart';
import 'sections/subtitles_group.dart';
import 'sections/support_section.dart';
import 'sections/timeouts_group.dart';
import 'sections/torrent_files_group.dart';
import 'sections/traffic_route_group.dart';
import 'sections/updates_section.dart';
import 'sections/video_compatibility_group.dart';
import 'sections/window_section.dart';

/// Where a category sits in the navigation: what you see and hear, how
/// torrents are found and fetched, and the app itself.
enum SettingsArea {
  watching('Watching'),
  torrents('Torrents'),
  app('App');

  const SettingsArea(this.label);

  final String label;
}

/// Settings pages, in navigation order. Each setting lives in exactly one,
/// the one a person would look in first; technical groups come last on it.
enum SettingsCategory {
  playback(
    SettingsArea.watching,
    'Playback',
    Icons.play_circle_outline_rounded,
    'Resuming, speed, intros and the next episode',
  ),
  video(
    SettingsArea.watching,
    'Video',
    Icons.movie_outlined,
    'Picture size and how videos are decoded',
  ),
  audio(
    SettingsArea.watching,
    'Audio & subtitles',
    Icons.subtitles_outlined,
    'Languages, volume and how subtitles look',
  ),
  torrents(
    SettingsArea.torrents,
    'Finding torrents',
    Icons.travel_explore_rounded,
    'Sources, quality and languages, for playing and downloading',
  ),
  streaming(
    SettingsArea.torrents,
    'Streaming',
    Icons.stream_rounded,
    'Buffering, and how long to wait for a slow torrent',
  ),
  downloads(
    SettingsArea.torrents,
    'Downloads',
    Icons.download_rounded,
    'Folder, queue, new episodes and smart downloads',
  ),
  network(
    SettingsArea.torrents,
    'Network',
    Icons.lan_outlined,
    'Speed limits, sharing, proxy and VPN',
  ),
  general(
    SettingsArea.app,
    'General',
    Icons.tune_rounded,
    'Theme, startup, the window and resetting settings',
  ),
  notifications(
    SettingsArea.app,
    'Notifications',
    Icons.notifications_outlined,
    'New episodes and finished downloads',
  ),
  sync(
    SettingsArea.app,
    'Sync & backup',
    Icons.sync_rounded,
    'Pair devices, stream between them and back up your progress',
  ),
  storage(
    SettingsArea.app,
    'Storage',
    Icons.storage_rounded,
    'Space for downloads, watched torrents and the cache',
  ),
  updates(
    SettingsArea.app,
    'Updates & about',
    Icons.system_update_alt_rounded,
    'Version, new releases and support',
  );

  const SettingsCategory(this.area, this.title, this.icon, this._subtitle);

  final SettingsArea area;
  final String title;
  final IconData icon;
  final String _subtitle;

  /// What the page holds on this device.
  String get subtitle => this == general && !supportsWindowCustomization
      ? 'Theme and resetting settings'
      : _subtitle;

  /// Categories in navigation order.
  static List<SettingsCategory> get available => values;

  /// The page's groups, top to bottom. Search ranks each on its own.
  List<Widget> get groups => switch (this) {
    playback => [
      StreamingScope((s, edit) => PlaybackGroup(settings: s, edit: edit)),
      const SkipGroup(),
    ],
    video => [
      StreamingScope((s, edit) => PictureGroup(settings: s, edit: edit)),
      StreamingScope(
        (s, edit) => VideoCompatibilityGroup(settings: s, edit: edit),
      ),
    ],
    audio => [
      StreamingScope((s, edit) => SoundGroup(settings: s, edit: edit)),
      StreamingScope((s, edit) => SubtitlesGroup(settings: s, edit: edit)),
    ],
    torrents => const [SourcesSection(), ChoosingSection()],
    streaming => [
      StreamingScope((s, edit) => BufferingGroup(settings: s, edit: edit)),
      StreamingScope((s, edit) => TimeoutsGroup(settings: s, edit: edit)),
    ],
    downloads => const [
      DownloadsGroup(),
      AutoDownloadGroup(),
      SmartDownloadGroup(),
    ],
    network => const [
      SpeedGroup(),
      SharingGroup(),
      TrafficRouteGroup(),
      FindingPeersGroup(),
    ],
    general => [
      const AppearanceSection(),
      if (supportsWindowCustomization) const WindowSection(),
      if (discordPresenceSupported) const DiscordGroup(),
      const ResetGroup(),
    ],
    notifications => const [NotificationsSection()],
    sync => const [DevicesSection(), BackupSection()],
    storage => [
      const DownloadSpaceGroup(),
      StreamingScope((s, edit) => TorrentFilesGroup(settings: s, edit: edit)),
      const CacheGroup(),
      const CacheFreshnessGroup(),
    ],
    updates => const [UpdatesSection(), SupportSection()],
  };
}
