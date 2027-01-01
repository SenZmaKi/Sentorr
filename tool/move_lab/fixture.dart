import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit/media_kit.dart';
import 'package:sentorr/imdb/models.dart';
import 'package:sentorr/library/models.dart';
import 'package:sentorr/library/notifier.dart';
import 'package:sentorr/player/engine.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/player/queue_builder.dart';
import 'package:sentorr/player/session.dart';
import 'package:sentorr/player/stream/parked_stream.dart';
import 'package:sentorr/torrents/engine.dart';
import 'package:sentorr/torrents/models.dart';

import 'options.dart';
import 'partial_source.dart';

/// Plays the run's video from this device's library, or from an unfinished
/// torrent.
Future<void> playFixture(
  ProviderContainer container,
  LabOptions options,
) async {
  final home = Directory('${options.root.path}/${options.role}');
  final file = await options.media.copy(
    '${home.path}/fixture.${options.media.path.split('.').last}',
  );
  final item = PlaybackItem(
    title: ImdbTitle(id: 'tt-move-lab', title: 'Move lab', runtimeSeconds: 600),
  );
  if (options.partial) {
    final source = await partialSource(
      container.read(torrentEngineProvider),
      file,
      item,
      home,
    );
    await container.read(parkedStreamsProvider).park(source);
  } else {
    const hash = '0000000000000000000000000000000000000001';
    await container
        .read(libraryProvider.notifier)
        .add(
          LibraryEntry(
            item: item,
            downloadId: 'lab-fixture',
            release: TorrentRelease(
              source: TorrentSourceId.pirateBay,
              name: 'Move lab',
              infoHash: hash,
              magnet: Uri.parse('magnet:?xt=urn:btih:$hash'),
              seeders: 0,
              sizeBytes: await file.length(),
            ),
            fileIndex: 0,
            path: file.path,
            addedAt: DateTime.now(),
          ),
        );
  }
  container
      .read(playerSessionProvider.notifier)
      .play(
        PlayTitle(item.title),
        queue: PlayQueue(
          items: [item],
          index: 0,
          kind: QueueKind.recommendations,
        ),
        start: const Duration(seconds: 3),
      );
  if (options.shown) return;
  // The page makes it with its next frame; asked for sooner, it would be one
  // that nothing keeps.
  await waitFor('the player', () => container.exists(playbackEngineProvider));
  final engine = container.read(playbackEngineProvider);
  await waitFor(
    'playback',
    () => engine.state.playing && engine.state.position.inSeconds >= 4,
  );
  if (options.sidecar) {
    final captions = await File('${home.path}/selected.srt')
        .writeAsString('1\n00:00:00,000 --> 00:09:00,000\nMoved caption\n');
    engine.streaming.subtitles.chooseTrack(
      SubtitleTrack.uri(captions.path, title: 'External English'),
    );
  }
}
