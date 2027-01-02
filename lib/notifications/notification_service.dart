import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';
import 'package:path/path.dart' as path;

import '../library/download_place.dart';
import '../shared/app_lifecycle.dart';
import '../shared/application_identity.dart';

final _log = Logger('sentorr.notifications');

final notificationServiceProvider = Provider<NotificationService>((ref) {
  final service = NotificationService();
  ref.onDispose(service.dispose);
  return service;
});

/// Whether the system lets notifications show; null when it can't be told.
/// Read again on returning to the app, as it changes in system settings.
final notificationsPermittedProvider = FutureProvider.autoDispose<bool?>((
  ref,
) async {
  ref.watch(
    AppLifecycleNotifier.provider.select((s) => s == AppLifecycleState.resumed),
  );
  try {
    return await ref.watch(notificationServiceProvider).systemPermission();
  } on PlatformException catch (error) {
    _log.warning('Could not read the notification permission: $error');
    return null;
  }
});

/// What a tapped notification points at.
sealed class NotificationTarget {
  const NotificationTarget();

  String get payload;

  static NotificationTarget? parse(String? payload) {
    final at = payload?.indexOf(':') ?? -1;
    if (at <= 0) return null;
    final (id, details) = _split(payload!.substring(at + 1));
    return switch (payload.substring(0, at)) {
      'series' when id.isNotEmpty => SeriesTarget(
        id,
        title: details['title'],
        season: int.tryParse(details['season'] ?? ''),
        episodeId: details['episode'],
      ),
      'updates' => const UpdatesTarget(),
      'downloads' => DownloadsTarget(switch (details) {
        {'item': final item} => DownloadedItem(item),
        {'season': final season} when id.isNotEmpty => switch (int.tryParse(
          season,
        )) {
          final n? => DownloadedSeason(id, n),
          null => null,
        },
        _ => null,
      }),
      _ => null,
    };
  }

  /// `id?key=value&…`; notifications from before details carry only an id.
  static (String, Map<String, String>) _split(String text) {
    final at = text.indexOf('?');
    if (at < 0) return (text, const {});
    try {
      return (
        text.substring(0, at),
        Uri.splitQueryString(text.substring(at + 1)),
      );
    } on Object catch (error) {
      _log.info('Opening a notification without its details: $error');
      return (text.substring(0, at), const {});
    }
  }

  static String _join(String id, Map<String, String?> details) {
    final known = {
      for (final MapEntry(:key, :value) in details.entries) key: ?value,
    };
    return known.isEmpty ? id : '$id?${Uri(queryParameters: known).query}';
  }
}

/// A series' page, at [season] or its episode [episodeId] when named.
class SeriesTarget extends NotificationTarget {
  const SeriesTarget(this.seriesId, {this.title, this.season, this.episodeId});
  final String seriesId;

  /// Names the page when the series is no longer followed.
  final String? title;
  final int? season;
  final String? episodeId;

  @override
  String get payload =>
      'series:${NotificationTarget._join(seriesId, {'title': title, 'season': season?.toString(), 'episode': episodeId})}';
}

class UpdatesTarget extends NotificationTarget {
  const UpdatesTarget();
  @override
  String get payload => 'updates:';
}

/// The Downloads page, at [place] when the notification is about one.
class DownloadsTarget extends NotificationTarget {
  const DownloadsTarget([this.place]);
  final DownloadPlace? place;

  @override
  String get payload => switch (place) {
    DownloadedItem(:final id) =>
      'downloads:${NotificationTarget._join('', {'item': id})}',
    DownloadedSeason(:final seriesId, :final season) =>
      'downloads:${NotificationTarget._join(seriesId, {'season': '$season'})}',
    // Told about movie by movie.
    DownloadedCollection() || null => 'downloads:',
  };
}

/// System notifications. Adapted from Senpwai's service; Android download
/// progress lives in the download foreground service instead.
class NotificationService {
  static const _newEpisodesChannel = 'new_episodes';
  static const _downloadsChannel = 'downloads_finished';

  final _plugin = FlutterLocalNotificationsPlugin();
  final _taps = StreamController<NotificationTarget>.broadcast();
  Future<bool>? _initialized;
  final _pending = <NotificationTarget>[];

  List<NotificationTarget> takePendingTargets() {
    final targets = List<NotificationTarget>.of(_pending);
    _pending.clear();
    return targets;
  }

  void _received(NotificationResponse response) {
    final target = NotificationTarget.parse(response.payload);
    if (target == null || _taps.isClosed) return;
    if (_taps.hasListener) {
      _taps.add(target);
    } else {
      _pending.add(target);
    }
  }

  /// Targets of notifications the viewer clicked.
  Stream<NotificationTarget> get taps => _taps.stream;

  /// Whether notifications can be shown here; false when the platform
  /// plugin is missing or failed to start.
  Future<bool> initialize() => _initialized ??= _initialize();

  Future<bool> _initialize() async {
    const darwin = DarwinInitializationSettings(
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
    );
    try {
      final ready = await _plugin.initialize(
        settings: InitializationSettings(
          android: const AndroidInitializationSettings(
            '@drawable/ic_notification',
          ),
          iOS: darwin,
          macOS: darwin,
          linux: LinuxInitializationSettings(
            defaultActionName: 'Open ${ApplicationIdentity.name}',
            defaultIcon: AssetsLinuxIcon('assets/images/sentorr-icon.png'),
          ),
          windows: WindowsInitializationSettings(
            // Each its own, or Windows takes one app's for the other's.
            appName: ApplicationIdentity.name,
            appUserModelId: ApplicationIdentity.windowsAppId,
            guid: ApplicationIdentity.windowsNotificationsId,
            iconPath: _windowsIconPath,
          ),
        ),
        onDidReceiveNotificationResponse: _received,
      );
      if (defaultTargetPlatform != TargetPlatform.linux) {
        final launch = await _plugin.getNotificationAppLaunchDetails();
        if (launch?.didNotificationLaunchApp == true &&
            launch?.notificationResponse != null) {
          _received(launch!.notificationResponse!);
        }
      }
      _log.info('Notifications ${ready == false ? 'declined' : 'ready'}');
      return ready ?? true;
    } catch (error, stack) {
      _log.warning('Notifications unavailable', error, stack);
      return false;
    }
  }

  /// Whether the system lets notifications show, without asking for it.
  /// Null when it can't be told, e.g. where no permission exists.
  Future<bool?> systemPermission() async {
    if (!await initialize()) return null;
    if (defaultTargetPlatform == TargetPlatform.macOS) {
      final options = await _plugin
          .resolvePlatformSpecificImplementation<
            MacOSFlutterLocalNotificationsPlugin
          >()
          ?.checkPermissions();
      return options?.isEnabled;
    }
    if (defaultTargetPlatform == TargetPlatform.android) {
      return _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >()
          ?.areNotificationsEnabled();
    }
    return null;
  }

  /// Opens the system's own notification settings for Sentorr.
  Future<void> openSystemSettings() async {
    try {
      await _plugin.openAppNotificationSettings();
    } on PlatformException catch (error) {
      _log.warning('Could not open notification settings: $error');
    }
  }

  /// Asks the system to allow notifications where it must be asked.
  Future<bool> requestPermission() async {
    if (!await initialize()) return false;
    final bool? granted;
    if (defaultTargetPlatform == TargetPlatform.macOS) {
      granted = await _plugin
          .resolvePlatformSpecificImplementation<
            MacOSFlutterLocalNotificationsPlugin
          >()
          ?.requestPermissions(alert: true, sound: true);
    } else if (defaultTargetPlatform == TargetPlatform.android) {
      granted = await _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >()
          ?.requestNotificationsPermission();
    } else {
      granted = true;
    }
    _log.info(
      'Notification permission ${granted == false ? 'denied' : 'granted'}',
    );
    return granted ?? true;
  }

  /// Whether the notification was shown; false when not permitted, so the
  /// caller can tell the viewer again later.
  Future<bool> showNewEpisode({
    required SeriesTarget target,
    required String title,
    required String body,
  }) async {
    final seriesId = target.seriesId;
    if (!await requestPermission()) {
      _log.info('Skipped notification for $seriesId: not permitted');
      return false;
    }
    _log.info('Showing notification for $seriesId: $body');
    await _plugin.show(
      // One per series: a later episode replaces an unread one.
      id: seriesId.hashCode & 0x7fffffff,
      title: title,
      body: body,
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          _newEpisodesChannel,
          'New episodes',
          channelDescription: 'New episodes of series you are watching.',
        ),
        macOS: DarwinNotificationDetails(
          presentBanner: true,
          presentList: true,
        ),
        windows: WindowsNotificationDetails(),
      ),
      payload: target.payload,
    );
    return true;
  }

  /// A download or season finished or failed; [key] replaces an earlier
  /// notification about the same thing.
  Future<void> showDownload({
    required String key,
    required String title,
    required String body,
    DownloadPlace? place,
  }) async {
    if (!await requestPermission()) {
      _log.info('Skipped download notification for $key: not permitted');
      return;
    }
    _log.info('Showing download notification for $key: $title');
    await _plugin.show(
      id: 'download:$key'.hashCode & 0x7fffffff,
      title: title,
      body: body,
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails(
          _downloadsChannel,
          'Finished downloads',
          channelDescription: 'Downloads that finished or failed.',
        ),
        macOS: DarwinNotificationDetails(
          presentBanner: true,
          presentList: true,
        ),
        windows: WindowsNotificationDetails(),
      ),
      payload: DownloadsTarget(place).payload,
    );
  }

  Future<void> showUpdateReady(String version) async {
    if (!await requestPermission()) return;
    await _plugin.show(
      id: 3602,
      title: 'Sentorr $version ready to install',
      body: 'Open Updates to install when you choose.',
      notificationDetails: const NotificationDetails(
        android: AndroidNotificationDetails('updates_ready', 'Ready updates'),
      ),
      payload: const UpdatesTarget().payload,
    );
  }

  String? get _windowsIconPath {
    if (!Platform.isWindows) return null;
    return path.join(
      File(Platform.resolvedExecutable).parent.path,
      'data',
      'flutter_assets',
      'assets',
      'images',
      'sentorr-icon.png',
    );
  }

  void dispose() => _taps.close();
}
