import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;
import 'package:torrent_stream/torrent_stream.dart';

import '../app/services.dart';
import '../downloads/background_hold.dart';
import '../downloads/manager.dart';
import '../player/session.dart';
import '../player/stream/subtitle_files.dart';
import '../settings/notifier.dart';
import '../shared/net/mobile_data.dart';
import '../shared/net/online.dart';
import '../torrents/engine.dart';
import '../torrents/metadata_files.dart';
import '../torrents/providers.dart';
import 'local_metadata.dart';
import 'models.dart';
import 'notifier.dart';
import 'planning_cancel.dart';
import 'subtitle_names.dart';
import 'torrent_guard.dart';

part 'subtitle_fetch.dart';

final _log = Logger('sentorr.library.subtitles');

/// Bootstrap starts it after the download queue is restored.
final librarySubtitlesProvider = Provider<LibrarySubtitles>((ref) {
  final subtitles = LibrarySubtitles(ref);
  ref.onDispose(subtitles.dispose);
  return subtitles;
});

/// Saves the subtitle files a torrent has beside a downloaded video, which
/// itself is the only file a download takes. Works through whatever has not
/// been looked at, so downloads from before this get theirs too: one at a
/// time, under the same holds as automatic downloads, except that what is
/// playing goes first. One nobody shares now is tried again on
/// reconnecting, when it plays, and on the next launch.
class LibrarySubtitles {
  LibrarySubtitles(
    this._ref, {
    this.delay = const Duration(seconds: 30),
    this.timeout = const Duration(minutes: 2),
  });
  final Ref _ref;

  /// Before the first one, so startup comes first.
  final Duration delay;

  /// How long one torrent may take to deliver its subtitles.
  final Duration timeout;

  /// Downloads already tried this run, by id and path.
  final _tried = <(String, String)>{};
  final _subscriptions = <ProviderSubscription<Object?>>[];
  Timer? _start;
  bool _running = false, _disposed = false;

  /// The playing item, while it still needs its turn.
  String? _playing;

  /// The download being fetched for, and what stops it.
  (String, CancelToken)? _current;

  void start() {
    if (_start != null || _disposed) return;
    _subscriptions
      ..add(_ref.listen(libraryProvider, (_, _) => _run()))
      ..add(
        _ref.listen(
          downloadsProvider.select(
            (all) => all.value?.where((d) => d.hasFinishedDownloading).length,
          ),
          (_, _) => _run(),
        ),
      )
      ..add(
        _ref.listen<bool>(onlineProvider, (was, online) {
          if (was == false && online) _tried.clear();
          _run();
        }),
      )
      ..add(_ref.listen(backgroundHoldProvider, (_, _) => _run()))
      ..add(
        _ref.listen<String?>(
          playerSessionProvider.select((s) => s?.current?.id),
          (_, id) => _play(id),
          fireImmediately: true,
        ),
      );
    _start = Timer(delay, _run);
  }

  void _play(String? id) {
    _playing = id;
    if (id == null) return;
    // Whatever else is being fetched can wait; it gets another turn.
    if (_current case (final other, final cancel) when other != id) {
      cancel.cancel('Playback comes first');
    }
    _run();
  }

  bool get _mobileAllowed =>
      _ref.read(settingsProvider).downloads.automaticOnMobileData ||
      !_ref.read(onMobileDataProvider);

  LibraryEntry? _next() {
    final library = _ref.read(libraryProvider.notifier);
    if (_playing case final id?
        when _ref.read(onlineProvider) && _mobileAllowed) {
      _playing = null;
      final entry = library.entry(id);
      if (entry != null && _needs(entry)) return entry;
    }
    // The start delay is for the ones nobody is waiting on.
    if ((_start?.isActive ?? true) ||
        _ref.read(backgroundHoldProvider) != null) {
      return null;
    }
    return _ref
        .read(libraryProvider)
        .where((e) => !_tried.contains((e.id, e.path)) && _needs(e))
        .firstOrNull;
  }

  bool _needs(LibraryEntry entry) =>
      entry.subtitles == null &&
      _ref.read(libraryProvider.notifier).stateOf(entry) is Downloaded;

  Future<void> _run() async {
    if (_running || _disposed) return;
    _running = true;
    try {
      while (!_disposed) {
        final entry = _next();
        if (entry == null) break;
        final cancel = CancelToken();
        _current = (entry.id, cancel);
        try {
          await _save(entry, cancel);
        } on Object catch (error, stack) {
          if (cancel.isCancelled) continue;
          _log.info('No subtitles for ${entry.item} yet: $error', null, stack);
        } finally {
          _current = null;
        }
        _tried.add((entry.id, entry.path));
      }
    } finally {
      _running = false;
    }
  }

  void dispose() {
    _disposed = true;
    _start?.cancel();
    _current?.$2.cancel('Closing');
    for (final s in _subscriptions) {
      s.close();
    }
  }
}
