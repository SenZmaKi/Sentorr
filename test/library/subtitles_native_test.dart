import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:libtorrent_dart/libtorrent_dart.dart';
import 'package:sentorr/app/services.dart';
import 'package:sentorr/downloads/background_hold.dart';
import 'package:sentorr/downloads/manager.dart';
import 'package:sentorr/downloads/models.dart';
import 'package:sentorr/imdb/models.dart';
import 'package:sentorr/library/models.dart';
import 'package:sentorr/library/notifier.dart';
import 'package:sentorr/library/subtitle_names.dart';
import 'package:sentorr/library/subtitles.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/shared/net/online.dart';
import 'package:sentorr/shared/persistence/app_paths.dart';
import 'package:sentorr/torrents/engine.dart';
import 'package:sentorr/torrents/models.dart';
import 'package:torrent_stream/torrent_stream.dart';

import '../../packages/torrent_stream/test/engine_support.dart';
import '../support/fake_library.dart';
import '../support/fake_queue.dart';
import '../support/settle_downloads.dart';

void main() {
  test('the engine fetches only the subtitles and leaves nothing', () async {
    final root = await Directory.systemTemp.createTemp('sentorr-subtitles-');
    final source = await Directory('${root.path}/seed/Film.2020')
        .create(recursive: true);
    await File('${source.path}/Film.2020.mkv')
        .writeAsBytes(List.generate(4 * 1024 * 1024, (i) => i % 251));
    await Directory('${source.path}/Subs').create();
    const text = '1\n00:00:00,000 --> 00:00:30,000\nHello\n';
    await File('${source.path}/Subs/2_English.srt').writeAsString(text);
    final metadata = createTorrentData(
      sourcePath: source.path,
      pieceSize: 64 * 1024,
    );
    final seed = createSessionFromTags([
      LibtorrentTagItem.settingsString(
        LibtorrentSettingsTag.listenInterfaces,
        '127.0.0.1:0',
      ),
      for (final tag in [
        LibtorrentSettingsTag.enableDht,
        LibtorrentSettingsTag.enableLsd,
        LibtorrentSettingsTag.enableUpnp,
        LibtorrentSettingsTag.enableNatpmp,
        LibtorrentSettingsTag.enableOutgoingUtp,
        LibtorrentSettingsTag.enableIncomingUtp,
      ])
        LibtorrentTagItem.settingsBool(tag, false),
    ]);
    final engine = loopbackEngine();
    final paths = await AppPaths.initialize(
      rootDirectory: Directory('${root.path}/app'),
    );
    ProviderContainer? container;
    try {
      final handle = seed.addTorrentData(
        torrentData: metadata,
        savePath: source.parent.path,
      );
      handle.unsetFlags(
        LibtorrentTorrentFlags.autoManaged | LibtorrentTorrentFlags.paused,
      );
      await settleUntil(
        () => handle.getStatus().state == 5 && seed.listenPort != 0,
      );
      final hash = await engine.add(
        TorrentSource.metadata(metadata),
        owner: 'probe',
        directory: '${root.path}/probe',
      );
      final files = await engine.metadata(hash);
      await engine.release(hash, 'probe');

      final library = await Directory('${root.path}/library/Film (2020)')
          .create(recursive: true);
      final video = File('${library.path}/Film (2020).mkv');
      await video.writeAsString('video');
      await File('${library.path}/.$hash.resume').writeAsBytes(metadata);
      container = ProviderContainer(
        overrides: [
          ...libraryOverrides([
            LibraryEntry(
              item: PlaybackItem(
                title: ImdbTitle(id: 'tt1', title: 'Film'),
              ),
              downloadId: 'd1',
              release: TorrentRelease(
                source: TorrentSourceId.pirateBay,
                name: 'Film',
                infoHash: hash,
                magnet: Uri.parse('magnet:?xt=urn:btih:$hash'),
                seeders: 1,
                sizeBytes: 1,
              ),
              fileIndex: files.firstWhere((f) => f.path.endsWith('.mkv')).index,
              path: video.path,
              addedAt: DateTime(2026),
            ),
          ]),
          appPathsProvider.overrideWithValue(paths),
          torrentEngineProvider.overrideWithValue(engine),
          downloadQueueProvider.overrideWithValue(FakeQueue(root)),
          downloadsProvider.overrideWith(
            (ref) => Stream.value(const <DownloadItem>[]),
          ),
          backgroundHoldProvider.overrideWithValue(null),
          internetProbeProvider.overrideWithValue(() async => true),
          librarySubtitlesProvider.overrideWith((ref) {
            final s = LibrarySubtitles(ref, delay: Duration.zero);
            ref.onDispose(s.dispose);
            return s;
          }),
        ],
      );
      container.read(librarySubtitlesProvider).start();
      await settleUntil(() => engine.torrent(hash) != null);
      await engine.addPeers(hash, [TorrentPeer('127.0.0.1', seed.listenPort)]);
      LibraryEntry entry() =>
          container!.read(libraryProvider.notifier).entry('tt1')!;
      await settleUntil(() => entry().subtitles != null);

      expect(entry().subtitles, ['Film (2020).2_English.srt']);
      final saved = await subtitlesBeside(video.path);
      expect(await saved.single.readAsString(), text);
      expect(await video.readAsString(), 'video');
      await settleUntil(() => engine.torrent(hash) == null);
      await settleUntil(() => paths.streamCacheDirectory.listSync().isEmpty);
    } finally {
      container?.dispose();
      await engine.close();
      seed.close();
      await root.delete(recursive: true);
    }
  });
}
