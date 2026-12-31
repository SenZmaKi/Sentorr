part of 'subtitles.dart';

/// Subtitle files the viewer opened from this device, listed among the
/// torrent's own. Theirs are negative indexes, which no torrent file has.
mixin _LoadedSubtitles on ChangeNotifier {
  abstract List<SubtitleDownload> files;

  /// The playing item, whose files are listed again whenever it reopens,
  /// such as from another torrent.
  String? Function()? get itemId;
  final _loadedPaths = <String?, Set<String>>{};
  int _lastLoaded = 0;

  /// Lists the file at [path], once, and returns its index; null when there
  /// is nothing there to show.
  int? _listLoaded(String path) {
    final listed = files.where((f) => f.loaded && f.path == path).firstOrNull;
    if (listed != null) return listed.file.index;
    final stat = File(path).statSync();
    if (stat.type != FileSystemEntityType.file || stat.size == 0) {
      _log.info('Subtitle file is no longer there: ${p.basename(path)}');
      return null;
    }
    final file = TorrentStreamFile(
      index: --_lastLoaded,
      path: p.basename(path),
      length: stat.size,
      isPadFile: false,
    );
    files = [
      for (final f in files)
        // Trying again replaces the try that failed.
        if (!(f.loaded && f.failed && f.file.path == file.path)) f,
      SubtitleDownload(file, bytes: stat.size, path: path),
    ];
    (_loadedPaths[itemId?.call()] ??= {}).add(path);
    return file.index;
  }

  /// Lists what was loaded for the item now open, and [remembered] from
  /// before the player closed. A file since deleted is left out.
  void _restoreLoaded(String? remembered) {
    final paths = {...?_loadedPaths[itemId?.call()], ?remembered};
    for (final path in paths) {
      if (_listLoaded(path) == null) _forgetLoaded(path);
    }
  }

  void _forgetLoaded(String path) {
    for (final paths in _loadedPaths.values) {
      paths.remove(path);
    }
  }

  /// MediaKit only logs a file mpv cannot read, so ask mpv what it shows.
  Future<void> _checkLoaded(Player player, String path) async {
    final native = player.platform;
    if (native is! NativePlayer) return;
    final shown = await native.getProperty(
      'current-tracks/sub/external-filename',
    );
    if (p.basename(shown) != p.basename(path)) {
      throw const FormatException('not a subtitle file mpv can read');
    }
  }
}
