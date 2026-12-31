import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';

import '../player/engine.dart';
import '../player/models.dart';
import '../player/session.dart';
import '../player/stream/torrent_playback.dart';
import '../settings/notifier.dart';
import 'detect/chapters.dart';
import 'detection.dart';
import 'introdb.dart';
import 'screenshots.dart';
import 'store.dart';
import 'theintrodb.dart';

/// Intro and credits detection for the player page's engine, following the
/// session's current item.
final skipDetectionProvider = Provider.autoDispose<SkipDetection>((ref) {
  final engine = ref.watch(playbackEngineProvider);
  final detection = SkipDetection(
    store: ref.read(skipStoreProvider),
    introDb: ref.read(introDbProvider),
    theIntroDb: ref.read(theIntroDbProvider),
    settings: () => ref.read(settingsProvider).skip,
    playback: _EnginePlayback(engine),
  );
  ref.listen(
    playerSessionProvider.select((s) => s?.current),
    (_, item) => detection.follow(item),
    fireImmediately: true,
  );
  ref.listen(
    settingsProvider.select((s) => s.skip),
    (_, _) => detection.settingsChanged(),
  );
  ref.onDispose(detection.dispose);
  return detection;
});

class _EnginePlayback implements SkipPlayback {
  _EnginePlayback(this.engine);

  final PlaybackEngine engine;

  @override
  Stream<Duration> get positions => engine.stream.position;

  @override
  Duration get duration => engine.state.duration;

  @override
  bool readyFor(PlaybackItem item) =>
      engine.streaming.item?.id == item.id &&
      engine.streaming.status.value?.stage == StreamStage.streaming;

  @override
  String? get mediaKey {
    final status = engine.streaming.status.value;
    if (status?.stage != StreamStage.streaming) return null;
    final torrent = status!.torrent;
    final file = status.transfer.selectedFile;
    final identity = torrent != null && file != null
        ? 'torrent:${torrent.release.infoHash.toLowerCase()}:${file.index}'
        : status.localFile != null
        ? '${status.peer ?? 'local'}:${status.localFile}'
        : source;
    return identity;
  }

  @override
  String? get source => engine.streaming.previewSource;

  @override
  bool downloaded(double start, double end) {
    final status = engine.streaming.status.value;
    final length = duration.inMilliseconds / 1000;
    if (status == null || length <= 0) return false;
    final from = start / length, to = math.min(1.0, end / length);
    // Spans are merged; one must cover the whole window.
    return status.downloadedSpans.any(
      (span) => span.start <= from + 1e-4 && span.end >= to - 1e-4,
    );
  }

  @override
  Future<List<FileChapter>> chapters() async {
    final native = engine.player.platform;
    if (native is! NativePlayer) return const [];
    final list = jsonDecode(await native.getProperty('chapter-list'));
    return [
      if (list is List)
        for (final c in list.whereType<Map<String, dynamic>>())
          if (c['time'] is num)
            (
              time: (c['time'] as num).toDouble(),
              title: c['title'] is String ? c['title'] as String : '',
            ),
    ];
  }

  @override
  FrameSampler? sampler() => switch (engine.player.platform) {
    final NativePlayer native => FrameSampler(
      native,
      canSample: () => engine.supportsFrameCapture,
    ),
    _ => null,
  };
}
