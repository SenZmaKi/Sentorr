import '../sync/shared_streams.dart';
import '../player/stream/session_config.dart';
import '../media/finder.dart';
import '../media/cached_media.dart';

import 'dart:io';

import '../shared/cleanup.dart';

import 'dart:async';

import '../shared/source_directory/repository.dart';
import '../updates/controller.dart';

import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';
import 'package:media_kit/media_kit.dart';
import 'package:window_manager/window_manager.dart' show windowManager;

import '../sync/peer_playback.dart';
import '../backup/notifier.dart';
import '../downloads/android/service.dart';
import '../downloads/manager.dart';
import '../downloads/taskbar_progress.dart';
import '../torrents/engine.dart';
import '../following/auto_downloads.dart';
import '../smart_downloads/controller.dart';
import '../following/notifier.dart';
import '../following/release_alerts.dart';
import '../following/recovery.dart';
import '../following/repository.dart';
import '../lists/notifier.dart';
import '../lists/repository.dart';
import '../lists/seed.dart';
import '../library/budget.dart';
import '../library/download_alerts.dart';
import '../library/download_stalls.dart';
import '../library/integrity_audit.dart';
import '../library/subtitles.dart';
import '../library/notifier.dart';
import '../library/planner.dart';
import '../library/queue_reconciliation.dart';
import '../library/playback.dart';
import '../library/repository.dart';
import '../notifications/notification_service.dart';
import '../player/lifecycle.dart';
import '../player/engine.dart';
import '../player/recovery.dart';
import '../player/media_session/media_controls.dart';
import '../player/session.dart';
import '../player/system_fonts.dart';
import '../player/queue_builder.dart';
import '../imdb/models.dart';
import '../torrents/resolution_models.dart';
import '../player/stream/parked_stream.dart';
import '../settings/models.dart';
import '../settings/notifier.dart';
import '../settings/repository.dart';
import '../shared/android_tv.dart';
import '../shared/errors/error_reports.dart';
import '../shared/graphics_cache.dart';
import '../shared/log.dart';
import '../shared/net/net.dart';
import '../shared/net/online.dart';
import '../shared/net/reconnect.dart';
import '../home/downloaded.dart';
import '../watching/models.dart';
import '../library/offline_warmup.dart';
import '../shared/persistence/app_paths.dart';
import '../shared/persistence/app_image_cache.dart';
import '../shared/persistence/credential_store.dart';
import '../shared/persistence/json_file_store.dart';
import '../shared/persistence/window_state_repository.dart';
import '../shared/provider_log_observer.dart';
import '../sync/copies.dart';
import '../sync/devices.dart';
import '../sync/link/hub.dart';
import '../sync/peers.dart';
import '../sync/repository.dart';
import '../sync/service.dart';
import '../sync/stay_awake.dart';
import '../ui/shared/desktop_tray_controller.dart';
import '../ui/shared/app_icon_controller.dart';
import '../ui/shared/theme/brand.dart';
import '../ui/shared/launch_at_startup_manager.dart';
import '../ui/shared/window_manager.dart';
import '../ui/shared/player_view.dart';
import '../watching/notifier.dart';
import '../watching/repository.dart';
import 'background_services.dart';
import 'services.dart';

class AppRuntime with WidgetsBindingObserver {
  AppRuntime._(
    this.container,
    this.network,
    this.repository,
    this.history,
    this.following,
    this.lists,
    this.tray,
  );
  final ProviderContainer container;
  final NetworkClient network;
  final SettingsRepository repository;
  final WatchHistoryRepository history;
  final FollowedSeriesRepository following;
  final WatchListsRepository lists;
  final DesktopTrayController tray;
  final window = WindowManager.getInstance();
  bool _quitting = false;
  Future<void>? _shutdown;
  Future<void>? _quit;
  Future<void>? _backgroundExit;

  /// Whether to stay in the tray, already there, for a launch at sign-in.
  /// Any doubt opens the window.
  Future<bool> startsInTray(List<String> arguments) async {
    if (!container.read(settingsProvider).window.startInTray) return false;
    final log = Logger('sentorr.app');
    try {
      if (!await LaunchAtStartupManager.launchedBySignIn(arguments)) {
        return false;
      }
      if (!tray.canHideWindow) {
        log.info('No tray to start in; opening the window');
        return false;
      }
      await tray.hideWindow();
      log.info('Started in the tray at sign-in');
      return true;
    } on Object catch (error, stack) {
      log.warning('Could not start in the tray', error, stack);
      return false;
    }
  }

  static Future<AppRuntime> initialize({
    Directory? rootDirectory,
    bool configureLoginStartup = true,
    ValueChanged<AppSettings>? onSettingsLoaded,
  }) async {
    WidgetsFlutterBinding.ensureInitialized();
    // The native video plugin links this framework. Loading another copy via
    // an environment override or framework search can pass an incompatible
    // player handle to its renderer and abort in m_config_cache_from_shadow.
    MediaKit.ensureInitialized(
      libmpv: Platform.isMacOS
          ? File(
              '${File(Platform.resolvedExecutable).parent.parent.path}'
              '/Frameworks/Mpv.framework/Mpv',
            ).resolveSymbolicLinksSync()
          : null,
    );
    setupLogger();
    ErrorReports.install();
    final log = Logger('sentorr.app');
    final clock = Stopwatch()..start();
    final paths = await AppPaths.initialize(rootDirectory: rootDirectory);
    await configureFileLogging(paths.logsDirectory);
    await shareSystemFonts(paths.directory('cache/fonts'));
    log.info(
      'Starting on ${Platform.operatingSystem} '
      '${Platform.operatingSystemVersion}, data in ${paths.rootDirectory.path}',
    );
    // Unsigned debug builds would ask for keychain access on every run.
    final credentials = kDebugMode ? null : CredentialStore();
    final repository = SettingsRepository(
      JsonFileStore(paths.settingsFile),
      credentials: credentials,
    );
    final settings = await repository.load();
    onSettingsLoaded?.call(settings);
    final history = WatchHistoryRepository(
      JsonFileStore(paths.watchHistoryFile),
    );
    final watched = await history.load();
    final following = FollowedSeriesRepository(
      JsonFileStore(paths.followedSeriesFile),
    );
    // Before following was saved, series came from the watch history.
    final saved = await following.load();
    final followed = saved == null
        ? followedFromHistory(watched)
        : recoverWatched(saved, watched);
    final lists = WatchListsRepository(JsonFileStore(paths.watchListsFile));
    // Before lists, following and the history said what was being watched.
    var listed = await lists.load();
    if (listed == null) {
      listed = seedLists(followed, watched);
      await lists.save(listed);
    }
    final library = LibraryRepository(JsonFileStore(paths.libraryFile));
    final devices = DevicesRepository(JsonFileStore(paths.devicesFile));
    final paired = await devices.load();
    final downloaded = await library.load();
    log.info(
      'Loaded settings, ${watched.length} watch history entries, '
      '${followed.length} followed series, ${listed.length} list entries '
      'and ${downloaded.length} downloads',
    );
    return initializeWithRollback((rollback) async {
      rollback.add(AppImageCache.dispose);
      AppImageCache.initialize(
        paths,
        maxSizeBytes: settings.imageCacheMaxBytes,
      );
      await configureGraphicsCache();
      final network = NetworkClient(
        cacheDirectory: paths.networkCacheDirectory.path,
        ttls: settings.cache.ttl,
        maxCacheBytes: settings.cache.maxBytes,
      );
      rollback.add(network.close);
      final tray = DesktopTrayController();
      rollback.add(tray.dispose);
      late final AppRuntime runtime;
      final reconnect = ReconnectReloader();
      late final ProviderContainer container;
      container = ProviderContainer(
        observers: [const ProviderLogObserver(), reconnect],
        retry: offlineAwareRetry(() => container.read(onlineProvider)),
        overrides: [
          prepareForUpdateProvider.overrideWithValue(() => runtime.flush()),
          quitApplicationProvider.overrideWithValue(() => runtime.quit()),
          appPathsProvider.overrideWithValue(paths),
          credentialStoreProvider.overrideWithValue(credentials),
          settingsRepositoryProvider.overrideWithValue(repository),
          initialSettingsProvider.overrideWithValue(settings),
          watchHistoryRepositoryProvider.overrideWithValue(history),
          initialWatchHistoryProvider.overrideWithValue(watched),
          followedSeriesRepositoryProvider.overrideWithValue(following),
          initialFollowedSeriesProvider.overrideWithValue(followed),
          watchListsRepositoryProvider.overrideWithValue(lists),
          initialWatchListsProvider.overrideWithValue(listed!),
          libraryRepositoryProvider.overrideWithValue(library),
          initialLibraryProvider.overrideWithValue(downloaded),
          devicesRepositoryProvider.overrideWithValue(devices),
          initialDevicesProvider.overrideWithValue((
            identity: paired.identity,
            devices: paired.devices,
          )),
          initialHouseholdProvider.overrideWithValue(paired.household),
          cachedStreamRestoreProvider.overrideWith(
            (ref) =>
                (id, hash) => openCachedStream(ref, id, hash),
          ),
          cachedStreamLibraryProvider.overrideWith(
            (ref) => (
              list: ref.read(torrentCacheProvider).saved,
              revision: ref.watch(torrentCacheRevisionProvider).value ?? 0,
            ),
          ),
          cachedPlaybackProvider.overrideWith(
            (ref) =>
                (item) => cachedPlaybackFor(ref, item),
          ),
          peerDownloadLookupProvider.overrideWith(
            (ref) =>
                (item) => verifiedPeerCopy(ref, item),
          ),
          peerPlaybackProvider.overrideWith(
            (ref) =>
                (item, excluded) => verifiedPeerSource(ref, item, excluded),
          ),
          peerSourceProvider.overrideWith(
            (ref) => ref.read(peersProvider.notifier).sourceFor,
          ),
          peerCopyProvider.overrideWith(
            (ref) =>
                (item, origin, reason) => ref
                    .read(peerCopiesProvider)
                    .copyIfOffered(item, origin: origin, reason: reason),
          ),
          networkClientProvider.overrideWithValue(network),
          networkFailuresProvider.overrideWithValue(network.networkFailures),
          appIconControllerProvider.overrideWithValue(
            AppIconController(tray: tray),
          ),
        ],
      );
      rollback.add(container.dispose);
      await container.read(sourceDirectoryProvider.notifier).initialize();
      unawaited(container.read(updatesProvider.notifier).initialize());
      unawaited(container.read(backupProvider.notifier).initialize());
      runtime = AppRuntime._(
        container,
        network,
        repository,
        history,
        following,
        lists,
        tray,
      );
      rollback.add(() async {
        try {
          if (supportsWindowCustomization) {
            await windowManager.setPreventClose(false);
          }
        } finally {
          runtime.window.dispose();
        }
      });
      final brand = SentorrBrand.resolve(
        settings.themeMode,
        WidgetsBinding.instance.platformDispatcher.platformBrightness,
      );
      // Set appearance before restoring bounds: maximizing can expose a native
      // window even before the explicit reveal.
      if (supportsWindowCustomization) await windowManager.ensureInitialized();
      final icons = container.read(appIconControllerProvider);
      await icons.updateSplash(settings.themeMode);
      await icons.update(brand);
      await runtime.window.init(
        settings.window,
        WindowStateRepository(store: JsonFileStore(paths.windowStateFile)),
      );
      try {
        if (configureLoginStartup) {
          await LaunchAtStartupManager.getInstance().init(
            settings.window.launchAtStartup,
          );
        }
      } catch (error, stack) {
        log.warning('Launch at login unavailable', error, stack);
      }
      await runtime.tray.initialize(
        initialIcon: brand.tray,
        quit: runtime.quit,
        prepareToQuit: runtime.dispose,
        checkFollowedSeries: container.read(releaseAlertsProvider).check,
      );
      await runtime.window.configureCloseHandler(() async {
        await runtime.pauseActivePlayback();
        final preferences = container.read(settingsProvider).window;
        if (preferences.closeToTray && runtime.tray.canHideWindow) {
          await runtime.flush();
          await runtime.tray.hideWindow();
        } else {
          await runtime.quit();
        }
      });
      await container.read(notificationServiceProvider).initialize();
      container.read(releaseAlertsProvider).start();
      rollback.add(() => container.read(torrentEngineProvider).close());
      rollback.add(() => container.read(downloadQueueProvider).dispose());
      await container
          .read(downloadQueueProvider)
          .initialize(container.read(settingsProvider).downloads.queue);
      // Before anything queues: an interrupted queueing leaves downloads
      // the library does not know.
      try {
        await container.read(queueReconciliationProvider).run();
      } on Object catch (error, stack) {
        log.warning(
          'Could not reconcile downloads with the library',
          error,
          stack,
        );
      }
      container.read(downloadAlertsProvider).start();
      container.read(downloadStallsProvider).start();
      if (Platform.isAndroid) {
        container
            .read(downloadServiceProvider)
            .start(exit: runtime.exitInBackground);
      }
      if (Platform.isWindows) container.read(taskbarProgressProvider).start();
      container.read(autoDownloadsProvider).start();
      container.read(smartDownloadsProvider).start();
      // Lowering the budget deletes what may go to fit it.
      container.read(downloadBudgetProvider);
      final sync = container.read(syncServiceProvider);
      rollback.add(sync.close);
      await sync.start();
      container.read(stayAwakeProvider);
      if (Platform.isAndroid) container.read(mediaControlsProvider).start();
      // Listens for failed requests from the start, whatever page is open,
      // and checks once rather than waiting for a request to time out.
      final checked = container.read(onlineProvider.notifier).check();
      reconnect.attach(container);
      checkOnLinkChange(container);
      container.read(offlineWarmupProvider);
      container.read(integrityAuditProvider).start();
      container.read(librarySubtitlesProvider).start();
      final recovery = await container.read(playbackRecoveryProvider).load();
      // A television has no corner player: it would cover the page, and Continue
      // watching offers the same video.
      if (recovery != null && !await detectAndroidTv()) {
        // Offline, a stream would only open to an empty player: restore it
        // once the check finds a connection, and otherwise leave it saved
        // for a later launch. What plays without one restores at once.
        if (container.read(playableOfflineProvider(recovery.id))) {
          _restorePlayback(container, recovery);
        } else {
          unawaited(
            checked.then((_) {
              // Unless the viewer already started something meanwhile.
              if (container.read(onlineProvider) &&
                  container.read(playerSessionProvider) == null) {
                _restorePlayback(container, recovery);
              }
            }),
          );
        }
      }
      WidgetsBinding.instance.addObserver(runtime);
      log.info('Application services ready in ${clock.elapsedMilliseconds}ms');
      return runtime;
    });
  }

  /// Saves everything pending; one store failing still saves the rest.
  Future<void> flush() => cleanupAll([
    () => container.read(playbackRecoveryProvider).flush(),
    () => container.read(downloadQueueProvider).flush(),
    () => container.read(settingsProvider.notifier).flushed,
    () => repository.store.flushed,
    () => history.store.flushed,
    () => following.store.flushed,
    () => lists.store.flushed,
    () => container.read(libraryRepositoryProvider).store.flushed,
    () => container.read(devicesRepositoryProvider).store.flushed,
    if (supportsWindowCustomization) window.flush,
    flushLogs,
  ]);

  @override
  Future<AppExitResponse> didRequestAppExit() async {
    await dispose();
    return AppExitResponse.exit;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    Logger('sentorr.app')
        .info('App lifecycle: ${state.name}, quitting=$_quitting');
    if (_quitting) return;
    if (state == AppLifecycleState.resumed) {
      // Back from the background: catch up with the other devices.
      container.read(socketHubProvider).wake('the app is back');
      unawaited(container.read(peersProvider.notifier).syncAll());
      return;
    }
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      flush().catchError((Object error, StackTrace stack) {
        Logger('sentorr.app').warning('Lifecycle flush failed', error, stack);
      });
    }
  }

  Future<void> dispose() => _shutdown ??= _dispose();

  /// Never throws: a player that cannot pause must not keep the window open
  /// or stop shutdown.
  Future<void> pauseActivePlayback() async {
    try {
      if (container.read(playerSessionProvider) != null) {
        await container.read(playbackEngineProvider).intent.pause();
      }
    } catch (error, stack) {
      Logger('sentorr.app').warning('Could not pause playback', error, stack);
    }
  }

  Future<void> _dispose() async {
    _quitting = true;
    Logger('sentorr.app').info('Shutting down');
    await pauseActivePlayback();
    // Read while the container lives: their last writes land after it goes.
    final library = container.read(libraryRepositoryProvider).store;
    final devices = container.read(devicesRepositoryProvider).store;
    await cleanupAll([
      tray.dispose,
      if (supportsWindowCustomization) window.hide,
      // Before the queue, engine and network they would use go.
      () => stopBackgroundServices(container),
      flush,
      () => container.read(playerLifecycleProvider).dispose(),
      () => container.read(playbackRecoveryProvider).flush(),
      () => container.read(parkedStreamsProvider).dispose(),
      () => container.read(taskbarProgressProvider).dispose(),
      () => container.read(downloadQueueProvider).dispose(),
      () => container.read(syncServiceProvider).close(),
      () => container.read(torrentEngineProvider).close(),
      () => WidgetsBinding.instance.removeObserver(this),
      window.dispose,
      network.close,
      AppImageCache.dispose,
      () async {
        runApp(const SizedBox.shrink());
        await WidgetsBinding.instance.endOfFrame;
      },
      container.dispose,
      () => history.store.flushed,
      () => following.store.flushed,
      () => lists.store.flushed,
      () => repository.store.flushed,
      () => library.flushed,
      () => devices.flushed,
      flushLogs,
    ]);
  }

  Future<void> quit() => _quit ??= _quitApplication();

  /// Ends an Android app kept running without a window, once its downloads
  /// finish. With no frames to unmount the UI, it saves and leaves.
  Future<void> exitInBackground() => _backgroundExit ??= _exitInBackground();

  Future<void> _exitInBackground() async {
    _quitting = true;
    final log = Logger('sentorr.app')..info('Exiting in the background');
    // A failing stage must not leave the process running without saving.
    await cleanupAll([
      () => container.read(downloadAlertsProvider).shown,
      () => stopBackgroundServices(container),
      flush,
      () => container.read(downloadQueueProvider).dispose(),
      () => container
          .read(torrentEngineProvider)
          .close()
          .timeout(
            const Duration(seconds: 10),
            onTimeout: () =>
                log.warning('Torrent engine did not close in 10s; exiting'),
          ),
      flushLogs,
    ]);
    exit(0);
  }

  Future<void> _quitApplication() async {
    await dispose();
    await windowManager.setPreventClose(false);
    await windowManager.destroy();
  }
}

/// Reopens the player, paused and minimised, where [recovery] left off.
void _restorePlayback(ProviderContainer container, WatchEntry recovery) {
  // Read now: a deferred restore runs after the viewer may have changed it.
  final streaming = container.read(settingsProvider).streaming;
  final item = recovery.item;
  final request = item.series == null
      ? PlayTitle(item.title)
      : PlayEpisode(
          item.series!,
          ImdbEpisode(
            title: item.title,
            seasonNumber: item.season,
            episodeNumber: item.episode,
          ),
          season: item.season,
        );
  final release = recovery.release;
  container
      .read(playerSessionProvider.notifier)
      .play(
        request,
        autoplay: false,
        start: PlaybackRecovery.start(recovery, settings: streaming),
        // It may have finished downloading since the checkpoint.
        remembered: true,
        torrent: release == null
            ? null
            : TorrentCandidate(
                release: release,
                score: 0,
                qualityScore: 0,
                availabilityScore: 0,
                sizeScore: 0,
                requiresFileSelection: release.isPack,
              ),
      );
  container.read(playerViewProvider.notifier).minimize();
}
