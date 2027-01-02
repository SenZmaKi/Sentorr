import 'dart:io';

import 'package:logging/logging.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

import '../application_identity.dart';

class AppPaths {
  AppPaths._(this.rootDirectory, this.defaultDownloadsDirectory);
  final Directory rootDirectory;

  /// Where downloads go unless the viewer chose a folder: a Sentorr folder
  /// in the system's downloads, or the app's own when there is none.
  final Directory defaultDownloadsDirectory;
  Directory directory(String name) =>
      Directory(path.join(rootDirectory.path, name));
  File get settingsFile =>
      File(path.join(rootDirectory.path, 'settings', 'settings.json'));
  File get windowStateFile =>
      File(path.join(rootDirectory.path, 'state', 'window.json'));
  File get githubStarPromptFile =>
      File(path.join(rootDirectory.path, 'state', 'github_star_prompt.json'));

  /// What was searched for on this device; never synced or backed up.
  File get recentSearchesFile =>
      File(path.join(rootDirectory.path, 'state', 'recent_searches.json'));
  File get nearbyDismissalsFile =>
      File(path.join(rootDirectory.path, 'state', 'nearby_dismissals.json'));
  File get previewHintFile =>
      File(path.join(rootDirectory.path, 'state', 'preview_hint.json'));

  /// Whether playback controls asked for notifications on this device yet.
  File get controlsPromptFile =>
      File(path.join(rootDirectory.path, 'state', 'controls_prompt.json'));
  File get playbackRecoveryFile =>
      File(path.join(rootDirectory.path, 'state', 'playback.json'));
  File get watchHistoryFile =>
      File(path.join(rootDirectory.path, 'state', 'watch_history.json'));
  File get followedSeriesFile =>
      File(path.join(rootDirectory.path, 'state', 'followed_series.json'));
  File get watchListsFile =>
      File(path.join(rootDirectory.path, 'state', 'watch_lists.json'));
  File get downloadsFile =>
      File(path.join(rootDirectory.path, 'state', 'downloads.json'));
  File get libraryFile =>
      File(path.join(rootDirectory.path, 'state', 'library.json'));
  File get smartDownloadsFile =>
      File(path.join(rootDirectory.path, 'state', 'smart_downloads.json'));

  /// Episodes auto-download leaves alone, as the viewer asked.
  File get autoDownloadSkipsFile =>
      File(path.join(rootDirectory.path, 'state', 'auto_download_skips.json'));

  /// This device's sync identity and the devices paired with it.
  File get devicesFile =>
      File(path.join(rootDirectory.path, 'state', 'devices.json'));
  Directory get networkCacheDirectory => directory('cache/http');
  Directory get imageCacheDirectory => directory('cache/images');

  /// Torrent streaming sessions keep their pieces in children of this,
  /// unless the viewer chose another torrent folder.
  Directory get streamCacheDirectory => directory('cache/streams');

  /// Which kept torrents were watched when, wherever they are saved.
  File get torrentCacheIndexFile =>
      File(path.join(rootDirectory.path, 'cache', 'metadata', 'torrents.json'));
  File get imageCacheMetadataFile =>
      File(path.join(rootDirectory.path, 'cache', 'metadata', 'images.json'));

  /// Intro and credits found per season, with the fingerprints that find them.
  File get skipSegmentsFile =>
      File(path.join(rootDirectory.path, 'cache', 'metadata', 'skip.json'));

  /// IMDb ids mapped to TMDB ids, kept for good and shared with paired
  /// devices.
  File get tmdbIdsFile =>
      File(path.join(rootDirectory.path, 'cache', 'metadata', 'tmdb_ids.json'));

  /// Which movies belong to which TMDB collection.
  File get collectionsFile => File(
    path.join(rootDirectory.path, 'cache', 'metadata', 'collections.json'),
  );
  File get sourceDirectoryFile =>
      File(path.join(rootDirectory.path, 'state', 'source-directory.json'));
  File get sourceDirectoryFetchStateFile => File(
    path.join(rootDirectory.path, 'state', 'source-directory-fetch.json'),
  );
  Directory get updatesDirectory => directory('updates');
  File get updateManifestFile =>
      File(path.join(updatesDirectory.path, 'manifest.json'));
  File get updateStateFile =>
      File(path.join(updatesDirectory.path, 'state.json'));
  Directory get logsDirectory => directory('logs');

  static Future<AppPaths> initialize({Directory? rootDirectory}) async {
    final root =
        rootDirectory ??
        Directory(
          path.join(
            (await getApplicationSupportDirectory()).path,
            ApplicationIdentity.dataDirectory,
          ),
        );
    final system = rootDirectory == null ? await _systemDownloads() : null;
    final paths = AppPaths._(
      root,
      Directory(
        system == null
            ? path.join(root.path, 'downloads')
            : path.join(system.path, ApplicationIdentity.name),
      ),
    );
    for (final name in [
      'settings',
      'state',
      'cache/http',
      'cache/images',
      'cache/metadata',
      'cache/streams',
      'logs',
      'updates',
    ]) {
      await paths.directory(name).create(recursive: true);
    }
    return paths;
  }

  static Future<Directory?> _systemDownloads() async {
    try {
      final folder = await getDownloadsDirectory();
      // The macOS sandbox hands out a link to the real folder; name that.
      if (folder == null || !await folder.exists()) return folder;
      return Directory(await folder.resolveSymbolicLinks());
    } catch (error) {
      Logger(
        'sentorr.paths',
      ).warning('No system downloads folder; downloading into app data', error);
      return null;
    }
  }
}
