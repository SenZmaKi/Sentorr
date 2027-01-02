import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:logging/logging.dart';
import 'package:media_kit/media_kit.dart';
import 'package:path/path.dart' as p;
import 'package:torrent_stream/torrent_stream.dart';

import '../../library/subtitle_names.dart';
import '../track_labels.dart';
import '../../settings/playback_preferences.dart';

part 'loaded_subtitles.dart';

final _log = Logger('sentorr.player.subtitles');

class SubtitleDownload {
  const SubtitleDownload(
    this.file, {
    this.bytes = 0,
    this.path,
    bool failed = false,
    this.attachmentFailed = false,
  }) : transferFailed = failed;
  final TorrentStreamFile file;
  final int bytes;
  final String? path;
  final bool transferFailed, attachmentFailed;

  /// Opened by the viewer rather than found with the video.
  bool get loaded => file.index < 0;
  bool get failed => transferFailed || attachmentFailed;
  bool get ready => path != null && !failed;
  double get progress => (bytes / file.length).clamp(0, 1);
  String get label => p.basenameWithoutExtension(file.path);
  String get status => failed
      ? 'Unavailable'
      : ready
      ? 'Ready'
      : 'Downloading ${(progress * 100).floor()}%';
}

/// Captions intent outlives an item's download. Native commands are serialized
/// so a late attachment cannot override Off or a newer selection. Off hides
/// them without deselecting and flushing mpv's packet cache.
class PlaybackSubtitles extends ChangeNotifier with _LoadedSubtitles {
  PlaybackSubtitles(
    this.player, {
    bool? defaultEnabled,
    this.defaultEnabledForItem,
    this.preferredLanguage,
    this.saved,
    this.onChoose,
    this.itemId,
  }) : _defaultEnabled = defaultEnabled,
       enabled = defaultEnabled ?? false {
    _tracks = player.stream.tracks.listen((_) {
      _apply();
      notifyListeners();
    });
  }
  final bool? _defaultEnabled;
  final bool Function()? defaultEnabledForItem;
  final ItemPlaybackPreferences? Function()? saved;
  final void Function({TrackPreference? subtitle, bool? enabled})? onChoose;
  final String Function()? preferredLanguage;
  @override
  final String? Function()? itemId;
  late final StreamSubscription<Tracks> _tracks;
  final Player player;

  /// Whether the video output can show a track; all of them without it.
  bool Function(SubtitleTrack track)? drawable;
  @override
  List<SubtitleDownload> files = const [];
  bool enabled;
  bool _explicit = false, _opened = false;
  int? selectedFile;
  SubtitleTrack? _embedded;
  String? _applied, _selectedKey;
  String? _language;
  ItemPlaybackPreferences? _preference;
  final _imports = <String, SubtitleTrack>{};
  Set<String>? _originalTrackIds;
  final _sidecarTitles = <String>{};
  int _generation = 0;
  Future<void> _commands = Future.value();
  StreamSubscription<List<TorrentSnapshot>>? _updates;

  SubtitleTrack? get _desired =>
      _embedded ??
      (selected?.ready == true
          ? SubtitleTrack.uri(selected!.path!, title: selected!.label)
          : null);

  /// The chosen track as the file describes it, shown or not.
  SubtitleTrack? get track {
    final desired = _desired;
    if (desired == null || desired.uri || desired.data) return desired;
    return player.state.tracks.subtitle
            .where((t) => t.id == desired.id)
            .firstOrNull ??
        desired;
  }

  bool _canDraw(SubtitleTrack track) => drawable?.call(track) ?? true;
  static String _key(SubtitleTrack track) => '${track.uri}:${track.id}';

  /// Hide stale text while another track or a pending download is selected.
  bool get visible =>
      enabled && _opened && _desired != null && _selectedKey == _key(_desired!);

  /// Caption intent can remain enabled while a file has no captions.
  /// Pending sidecars count so their download progress stays selected.
  bool get active =>
      enabled && (embedded.isNotEmpty || files.any((f) => !f.failed));

  bool get available => files.isNotEmpty || embedded.isNotEmpty;
  List<SubtitleTrack> get embedded => player.state.tracks.subtitle
      .where(
        (t) =>
            t.id != 'no' &&
            t.id != 'auto' &&
            !t.uri &&
            !t.data &&
            (_originalTrackIds == null ||
                _originalTrackIds!.contains(t.id) ||
                !_sidecarTitles.contains(t.title)),
      )
      .toList();

  /// The chosen track inside the video, when captions come from there.
  SubtitleTrack? get embeddedTrack => _embedded;
  SubtitleDownload? get selected =>
      files.where((f) => f.file.index == selectedFile).firstOrNull;
  String get status => !enabled ? 'Off' : selected?.status ?? 'On';

  Future<void> reset() {
    _generation++;
    unawaited(_updates?.cancel());
    _updates = null;
    files = const [];
    selectedFile = null;
    _embedded = null;
    _applied = _selectedKey = null;
    _imports.clear();
    _originalTrackIds = null;
    _sidecarTitles.clear();
    _opened = false;
    _language = null;
    _preference = null;
    if (saved != null) _explicit = false;
    notifyListeners();
    return _commands;
  }

  /// Lists subtitle [saved] beside the playing download [video]. Again as
  /// more arrive: those already listed keep their place and selection.
  void showSaved(String video, List<File> saved) {
    final known = {for (final f in files) f.path};
    final added = [
      for (final file in saved)
        if (!known.contains(file.path))
          if (file.statSync() case final stat
              when stat.type == FileSystemEntityType.file && stat.size > 0)
            (file.path, stat.size),
    ];
    if (added.isEmpty) return;
    files = [
      ...files,
      for (final (n, (path, size)) in added.indexed)
        SubtitleDownload(
          TorrentStreamFile(
            index: files.length + n,
            path: '${savedSubtitleLabel(path, video)}.srt',
            length: size,
            isPadFile: false,
          ),
          bytes: size,
          path: path,
        ),
    ];
    notifyListeners();
    _apply();
  }

  void watch(TorrentStreamSession session, List<TorrentStreamFile> sidecars) {
    final generation = _generation;
    files = [
      for (final f in sidecars) SubtitleDownload(f),
      ...files.where((f) => f.loaded),
    ];
    notifyListeners();
    if (sidecars.isEmpty) return;
    void observe(List<TorrentSnapshot> torrents) {
      if (generation != _generation) return;
      final torrent = torrents
          .where((t) => t.infoHash == session.infoHash)
          .firstOrNull;
      if (torrent == null) return;
      files = [for (final f in files) f.loaded ? f : _download(f, torrent)];
      notifyListeners();
      _apply();
    }

    _updates = session.engine.states.listen(
      observe,
      onError: (Object error) {
        if (generation != _generation) return;
        _log.info('Subtitle downloads stopped: $error');
        _failDownloads();
      },
    );
    final snapshot = session.engine.torrent(session.infoHash!);
    if (snapshot != null) observe([snapshot]);
    // Fetched, not wanted: in a shared download folder they stay the
    // stream's to evict rather than becoming the viewer's saved files.
    unawaited(
      session.engine
          .fetch(session.infoHash!, session.owner, {
            for (final f in sidecars) f.index,
          })
          .catchError((Object error) {
            if (generation != _generation) return;
            _log.info('Could not request subtitle files: $error');
            _failDownloads();
          }),
    );
  }

  SubtitleDownload _download(SubtitleDownload value, TorrentSnapshot torrent) {
    final file = value.file;
    final bytes = torrent.bytesOf(file.index).clamp(0, file.length);
    final path = p.normalize(p.join(torrent.savePath, file.path));
    final safe = p.isWithin(p.normalize(torrent.savePath), path);
    return SubtitleDownload(
      file,
      bytes: bytes,
      path: bytes == file.length && safe ? path : null,
      // A verified, readable sidecar can still be attached when another
      // part of the torrent fails. Snapshot errors can clear on later updates;
      // native attachment failures stay unavailable for this selection.
      failed: !safe || (torrent.error != null && bytes < file.length),
      attachmentFailed: value.attachmentFailed,
    );
  }

  void _failDownloads() {
    files = [
      for (final f in files)
        if (f.loaded)
          f
        else
          SubtitleDownload(
            f.file,
            bytes: f.bytes,
            path: f.path,
            failed: !f.ready,
            attachmentFailed: f.attachmentFailed,
          ),
    ];
    notifyListeners();
  }

  void opened() {
    _language = trackLanguage(preferredLanguage?.call() ?? '', null);
    _preference = saved?.call();
    _restoreLoaded(_preference?.subtitle?.path);
    _opened = true;
    final track = player.state.track.subtitle;
    if (track.id != 'no' && track.id != 'auto') {
      _selectedKey = _key(track);
      if (!_explicit) _embedded = track;
    }
    if (!_explicit) {
      enabled =
          _preference?.captionsEnabled ??
          defaultEnabledForItem?.call() ??
          _defaultEnabled ??
          (_embedded != null);
    }
    _apply();
    notifyListeners();
  }

  /// A peer's sidecar travels as text, never as its device-local file path.
  /// Keep it transient so settings do not contain subtitle payloads.
  void restoreExternal(String data, {String? title, required bool enabled}) {
    selectedFile = null;
    _embedded = SubtitleTrack.data(data, title: title);
    _explicit = true;
    this.enabled = enabled;
    _apply();
    notifyListeners();
  }

  void toggle() => enabled ? off() : on();
  void on() {
    _explicit = true;
    enabled = true;
    onChoose?.call(enabled: true);
    if (selectedFile == null && _embedded == null) _chooseDefault();
    _apply();
    notifyListeners();
  }

  void off() {
    _explicit = true;
    enabled = false;
    onChoose?.call(enabled: false);
    _apply();
    notifyListeners();
  }

  /// Lists the subtitle file the viewer opened at [path], and shows it.
  void load(String path) {
    final index = _listLoaded(path);
    if (index != null) chooseFile(index);
  }

  void chooseFile(int index) {
    selectedFile = index;
    final file = selected;
    if (file != null) {
      onChoose?.call(
        subtitle: TrackPreference(
          '$index',
          file.label,
          null,
          file: true,
          path: file.loaded ? file.path : null,
        ),
        enabled: true,
      );
    }
    _embedded = null;
    _explicit = enabled = true;
    _apply();
    notifyListeners();
  }

  void chooseTrack(SubtitleTrack track) {
    onChoose?.call(
      subtitle: TrackPreference(track.id, track.title, track.language),
      enabled: true,
    );
    selectedFile = null;
    _embedded = track;
    _explicit = enabled = true;
    _apply();
    notifyListeners();
  }

  void _chooseDefault() {
    final stored = (_opened ? _preference : saved?.call())?.subtitle;
    if (stored != null) {
      if (stored.file) {
        final match = files
            .where(
              (f) =>
                  !f.failed &&
                  (stored.path == null
                      ? f.label == stored.title
                      : f.path == stored.path),
            )
            .firstOrNull;
        if (match != null) {
          selectedFile = match.file.index;
          _embedded = null;
          return;
        }
      } else {
        final matches = embedded
            .where((t) => stored.matches(t.id, t.title, t.language))
            .toList();
        final match =
            matches.where((t) => t.id == stored.id).firstOrNull ??
            matches.firstOrNull;
        if (match != null) {
          _embedded = match;
          selectedFile = null;
          return;
        }
      }
    }
    final language = _opened
        ? _language
        : trackLanguage(preferredLanguage?.call() ?? '', null);
    if (language != null) {
      final matches = embedded
          .where((t) => trackLanguage(t.title, t.language) == language)
          .toList();
      final match = matches.where(_canDraw).firstOrNull;
      if (match != null) {
        _embedded = match;
        selectedFile = null;
        return;
      }
      final sidecar = files
          .where((f) => !f.failed && trackLanguage(f.label, null) == language)
          .firstOrNull;
      if (sidecar != null) {
        _embedded = null;
        selectedFile = sidecar.file.index;
        return;
      }
      // Better the right language, which the viewer can make room for.
      if (matches.isNotEmpty) {
        _embedded = matches.first;
        selectedFile = null;
        return;
      }
    }
    if (selectedFile == null && _embedded == null) {
      _embedded = embedded.where(_canDraw).firstOrNull;
      if (_embedded == null) {
        selectedFile = files.firstOrNull?.file.index;
        if (selectedFile == null) _embedded = embedded.firstOrNull;
      }
    }
  }

  void _apply() {
    if (!_opened || !enabled) return;
    if (!_explicit || (selectedFile == null && _embedded == null)) {
      _chooseDefault();
    }
    final sidecar = selected;
    final track = _desired;
    if (track == null) return;
    final key = _key(track);
    if (_applied == key) return;
    _applied = key;
    if (track.uri) {
      // MediaKit also reports imported files as numeric native tracks.
      // Keep them in the sidecar rows, while retaining original embedded ones.
      _originalTrackIds ??= {for (final t in embedded) t.id};
      _sidecarTitles.add(track.title!);
    }
    final generation = _generation;
    _commands = _commands.then((_) async {
      if (generation != _generation || _applied != key) return;
      if (!enabled) {
        _applied = null;
        return;
      }
      try {
        // A previously imported sidecar is selected by its native ID, rather
        // than sub-add, which would create a duplicate track on every return.
        await player.setSubtitleTrack(_imports[track.id] ?? track);
        if (generation != _generation) return;
        if (sidecar?.loaded == true && !_imports.containsKey(track.id)) {
          await _checkLoaded(player, track.id);
          if (generation != _generation) return;
        }
        _selectedKey = key;
        if (track.uri && !_imports.containsKey(track.id)) {
          final native = player.platform;
          final id = native is NativePlayer
              ? await native.getProperty('sid')
              : null;
          if (generation != _generation) return;
          if (id != null && id != 'no' && id != 'auto') {
            _imports[track.id] = SubtitleTrack(id, track.title, track.language);
          }
        }
        notifyListeners();
      } on Object catch (error) {
        if (generation != _generation || _applied != key) return;
        _log.info(
          'Could not show subtitles ${track.title ?? track.id}: $error',
        );
        _applied = null;
        if (sidecar != null) {
          files = [
            for (final f in files)
              f.file.index == sidecar.file.index
                  ? SubtitleDownload(
                      f.file,
                      bytes: f.bytes,
                      attachmentFailed: true,
                    )
                  : f,
          ];
          if (sidecar.loaded) {
            _forgetLoaded(track.id);
            // Remembered from before rather than just chosen.
            if (!_explicit) {
              selectedFile = null;
              _apply();
            }
          }
        }
        notifyListeners();
      }
    });
  }

  @override
  void dispose() {
    _generation++;
    unawaited(_updates?.cancel());
    unawaited(_tracks.cancel());
    super.dispose();
  }
}
