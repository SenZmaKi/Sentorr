import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../following/notifier.dart';
import '../library/playback.dart';
import '../lists/notifier.dart';
import '../settings/notifier.dart';
import '../shared/cleanup.dart';
import '../torrents/match.dart';
import '../watching/models.dart';
import '../watching/next_episode.dart';
import '../watching/notifier.dart';
import 'engine.dart';
import 'next_warmup.dart';
import 'progress_tracker.dart';
import 'recovery.dart';
import 'session.dart';
import 'preparation.dart';
import 'stream/stream_status.dart';
import 'torrent_lookup.dart';
import 'torrent_search.dart';

/// What follows an open engine: recovery checkpoints, watch progress and
/// warming the next item's torrent. [dispose] saves a last checkpoint.
typedef PlaybackTracking = ({
  ProgressTracker progress,
  Future<void> Function() dispose,
});

PlaybackTracking trackPlayback(
  Ref ref,
  PlaybackEngine engine,
  PlayerSession? Function() activeSession,
) {
  final recovery = ref.read(playbackRecoveryProvider);
  Future<void> checkpoint() async {
    final item = engine.streaming.item;
    if (item == null ||
        activeSession()?.current?.id != item.id ||
        engine.streaming.status.value?.stage != StreamStage.streaming) {
      return;
    }
    await recovery.save(
      engine.state.completed && !engine.streaming.cutShort
          ? null
          : WatchEntry.of(
              item,
              position: engine.state.position,
              duration: engine.state.duration,
              release: engine.streaming.status.value?.torrent?.release,
            ),
    );
  }

  recovery.checkpoint = checkpoint;
  var savedSecond = -1;
  final recovering = engine.stream.position.listen((position) {
    if (position.inSeconds == savedSecond) return;
    savedSecond = position.inSeconds;
    checkpoint().ignore();
  });
  final completed = engine.stream.completed.listen((done) {
    if (done) checkpoint().ignore();
  });
  final progress = _progressTracker(ref, engine);
  engine.onSeeked = progress.seeked;
  final warmup = _warmNext(ref, engine);
  return (
    progress: progress,
    dispose: () => cleanupAll([
      checkpoint,
      () {
        if (recovery.checkpoint == checkpoint) recovery.checkpoint = null;
      },
      recovering.cancel,
      completed.cancel,
      warmup,
      progress.dispose,
    ]),
  );
}

ProgressTracker _progressTracker(Ref ref, PlaybackEngine engine) {
  final history = ref.read(watchHistoryProvider.notifier);
  final following = ref.read(followedSeriesProvider.notifier);
  final lists = ref.read(watchListsProvider.notifier);
  final nextEpisodes = ref.read(savedNextEpisodesProvider.notifier);
  return ProgressTracker(
    engine.player,
    // The stream's own item, not the session's: the session moves on
    // before the player stops the previous one.
    canRecord: (item) =>
        engine.streaming.item?.id == item.id &&
        engine.streaming.status.value?.stage == StreamStage.streaming,
    // The stores log failed writes and the next save retries them.
    save: (item, position, duration) async {
      final historySave = history.record(
        item,
        position: position,
        duration: duration,
        release: engine.streaming.item?.id == item.id
            ? engine.streaming.status.value?.torrent?.release
            : null,
      );
      await Future.wait([
        historySave,
        following.record(item, position: position, duration: duration),
        lists.record(item, position: position, duration: duration),
      ]);
      unawaited(nextEpisodes.prepare(item));
    },
  );
}

/// Prepares the next queue item's torrent while this one plays; returns
/// what stops it.
Future<void> Function() _warmNext(Ref ref, PlaybackEngine engine) {
  final warmup = NextTorrentWarmup(
    prepared: ref.read(preparedStreamsProvider),
    // A missing download stops to ask rather than stream; see MissingFile.
    available: (item) =>
        offlineSourceFor(ref, item) != null ||
        missingDownloadFor(ref, item) != null,
    find: (item, cancel) async {
      final resolution = await ref.read(torrentSearchProvider)(
        item,
        cancel: cancel,
      );
      if (!ref.mounted || cancel.isCancelled) return null;
      final match = TorrentMatch.of(
        resolution,
        torrentPreferencesFor(ref.read(settingsProvider).torrents),
      );
      return match?.exact == true ? match!.candidate : null;
    },
  );
  bool streaming() =>
      engine.streaming.status.value?.stage == StreamStage.streaming;
  ref.listen(playerSessionProvider.select((s) => s?.queue), (_, queue) {
    warmup.update(
      queue,
      engine.state.position,
      engine.state.duration,
      playing: false,
    );
  });
  final warming = engine.stream.position.listen((position) {
    // The player still reports while it closes, after this provider has gone.
    if (!ref.mounted || !streaming()) return;
    final queue = ref.read(playerSessionProvider)?.queue;
    if (engine.streaming.item?.id != queue?.current.id) return;
    warmup.update(
      queue,
      position,
      engine.state.duration,
      playing: engine.state.playing,
    );
  });
  final warmingPlaying = engine.stream.playing.listen((playing) {
    if (!ref.mounted) return;
    final queue = ref.read(playerSessionProvider)?.queue;
    warmup.update(
      queue,
      engine.state.position,
      engine.state.duration,
      playing: playing && streaming(),
    );
  });
  return () =>
      cleanupAll([warmup.dispose, warming.cancel, warmingPlaying.cancel]);
}
