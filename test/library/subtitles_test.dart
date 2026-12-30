import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/app/services.dart';
import 'package:sentorr/downloads/background_hold.dart';
import 'package:sentorr/downloads/manager.dart';
import 'package:sentorr/downloads/models.dart';
import 'package:sentorr/imdb/models.dart';
import 'package:sentorr/library/library_files.dart';
import 'package:sentorr/library/models.dart';
import 'package:sentorr/library/notifier.dart';
import 'package:sentorr/library/subtitle_names.dart';
import 'package:sentorr/library/subtitles.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/player/queue_builder.dart';
import 'package:sentorr/player/session.dart';
import 'package:sentorr/settings/models.dart';
import 'package:sentorr/shared/net/mobile_data.dart';
import 'package:sentorr/shared/net/online.dart';
import 'package:sentorr/shared/persistence/app_paths.dart';
import 'package:sentorr/torrents/engine.dart';
import 'package:sentorr/torrents/models.dart';
import 'package:torrent_stream/torrent_stream.dart';

import '../support/fake_library.dart';
import '../support/fake_playback.dart';
import '../support/fake_queue.dart';
import '../support/settle_downloads.dart';

class _Session extends PlayerSessionNotifier {
  @override
  PlayerSession? build() => null;

  void open(PlaybackItem item) => state = PlayerSession(
    request: PlayTitle(item.title),
    queue: PlayQueue(items: [item], index: 0, kind: QueueKind.recommendations),
  );
}

/// Delivers whatever is fetched, unless nobody [shares].
class _Engine extends FakeStreamingEngine {
  _Engine(this.folder, this.files);
  final Directory folder;
  final List<TorrentStreamFile> files;
  bool shares = true;
  final fetched = <Set<int>>[], storages = <TorrentStorage>[];

  @override
  Future<String> add(
    TorrentSource source, {
    required String owner,
    required String directory,
    TorrentStorage storage = TorrentStorage.temporary,
    List<TorrentPeer> peers = const [],
  }) {
    storages.add(storage);
    return super.add(source, owner: owner, directory: directory);
  }

  @override
  Future<List<TorrentStreamFile>> metadata(
    String infoHash, {
    Duration? timeout,
  }) async => files;

  @override
  Future<void> fetch(String infoHash, String owner, Set<int> indices) async {
    fetched.add(indices);
    if (!shares) return;
    for (final i in indices) {
      final file = File('${folder.path}/${files[i].path}');
      await file.create(recursive: true);
      await file.writeAsString('subtitle $i');
    }
    snapshots[infoHash] = TorrentSnapshot(
      infoHash: infoHash,
      savePath: folder.path,
      storage: TorrentStorage.temporary,
      files: files,
      fileBytes: [
        for (final f in files) indices.contains(f.index) ? f.length : 0,
      ],
    );
  }

  @override
  Future<void> release(
    String infoHash,
    String owner, {
    bool deleteFiles = false,
  }) async {
    expect(deleteFiles, isFalse, reason: 'a download may share the torrent');
    released.add(owner);
  }
}

String _file(int length, List<String> path) =>
    'd6:lengthi${length}e4:pathl${path.map((s) => '${s.length}:$s').join()}ee';

void main() {
  late Directory root;
  late AppPaths paths;
  late _Engine engine;
  late ProviderContainer container;

  final info =
      'd5:filesl${_file(900, ['Movie.2020.mkv'])}'
      '${_file(10, ['Subs', '2_English.srt'])}'
      '${_file(10, ['Movie.2020.fr.srt'])}'
      'e4:name10:Movie.2020e';
  final plain = 'd6:lengthi900e4:name9:Movie.mkve';
  const files = [
    TorrentStreamFile(
      index: 0,
      path: 'Movie.2020/Movie.2020.mkv',
      length: 900,
      isPadFile: false,
    ),
    TorrentStreamFile(
      index: 1,
      path: 'Movie.2020/Subs/2_English.srt',
      length: 10,
      isPadFile: false,
    ),
    TorrentStreamFile(
      index: 2,
      path: 'Movie.2020/Movie.2020.fr.srt',
      length: 10,
      isPadFile: false,
    ),
  ];

  /// A finished download from before subtitles, its metadata only in the
  /// resume state beside it.
  Future<LibraryEntry> downloaded(String id, String info) async {
    final hash = sha1.convert(utf8.encode(info)).toString();
    final folder = Directory('${root.path}/library/$id');
    await folder.create(recursive: true);
    final video = File('${folder.path}/$id (2020).mkv');
    await video.writeAsString('video');
    await File('${folder.path}/.$hash.resume')
        .writeAsBytes(Uint8List.fromList(utf8.encode('d4:info${info}e')));
    return LibraryEntry(
      item: PlaybackItem(
        title: ImdbTitle(id: id, title: id),
      ),
      downloadId: 'download-$id',
      release: TorrentRelease(
        source: TorrentSourceId.pirateBay,
        name: id,
        infoHash: hash,
        magnet: Uri.parse('magnet:?xt=urn:btih:$hash'),
        seeders: 1,
        sizeBytes: 900,
      ),
      fileIndex: 0,
      path: video.path,
      addedAt: DateTime(2026),
    );
  }

  void start(
    List<LibraryEntry> library, {
    BackgroundHold? hold,
    Duration timeout = const Duration(seconds: 5),
  }) {
    container = ProviderContainer(
      overrides: [
        ...libraryOverrides(library),
        initialSettingsProvider.overrideWithValue(const AppSettings()),
        appPathsProvider.overrideWithValue(paths),
        torrentEngineProvider.overrideWithValue(engine),
        downloadQueueProvider.overrideWithValue(FakeQueue(root)),
        downloadsProvider.overrideWith(
          (ref) => Stream.value(const <DownloadItem>[]),
        ),
        backgroundHoldProvider.overrideWithValue(hold),
        playerSessionProvider.overrideWith(_Session.new),
        onMobileDataProvider.overrideWithValue(false),
        internetProbeProvider.overrideWithValue(() async => true),
        librarySubtitlesProvider.overrideWith((ref) {
          final s = LibrarySubtitles(
            ref,
            delay: Duration.zero,
            timeout: timeout,
          );
          ref.onDispose(s.dispose);
          return s;
        }),
      ],
    );
    container.read(librarySubtitlesProvider).start();
  }

  LibraryEntry entry(String id) =>
      container.read(libraryProvider.notifier).entry(id)!;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('sentorr-subtitles-');
    paths = await AppPaths.initialize(rootDirectory: root);
    engine = _Engine(Directory('${root.path}/torrent'), files);
  });
  tearDown(() async {
    container.dispose();
    await engine.updates.close();
    await root.delete(recursive: true);
  });

  test('an existing download gets its subtitles, and deletes them', () async {
    start([await downloaded('tt1', info)]);
    await settleUntil(() => entry('tt1').subtitles != null);

    expect(entry('tt1').subtitles, [
      'tt1 (2020).2_English.srt',
      'tt1 (2020).fr.srt',
    ]);
    expect(engine.storages, [TorrentStorage.temporary]);
    await settleUntil(() => engine.released.length == 1);
    final beside = await subtitlesBeside(entry('tt1').path);
    expect(beside, hasLength(2));
    expect(await beside.first.readAsString(), 'subtitle 1');
    expect(
      savedSubtitleLabel(beside.first.path, entry('tt1').path),
      '2_English',
    );
    expect(LibraryEntry.fromJson(entry('tt1').toJson())!.subtitles, [
      'tt1 (2020).2_English.srt',
      'tt1 (2020).fr.srt',
    ]);

    await deleteLibraryFile(
      entry('tt1'),
      others: const [],
      root: '${root.path}/library',
    );
    expect(await Directory('${root.path}/library/tt1').exists(), isFalse);
  });

  test('a torrent without any is settled without contacting it', () async {
    start([await downloaded('tt2', plain)]);
    await settleUntil(() => entry('tt2').subtitles != null);
    expect(entry('tt2').subtitles, isEmpty);
    expect(engine.sources, isEmpty);
  });

  test(
    'one nobody shares is left to try again, and the next goes on',
    () async {
      engine.shares = false;
      start([
        await downloaded('tt1', info),
        await downloaded('tt2', plain),
      ], timeout: const Duration(milliseconds: 50));
      await settleUntil(() => entry('tt2').subtitles != null);
      expect(entry('tt1').subtitles, isNull);
      expect(engine.released, ['subtitles:tt1']);
    },
  );

  test('a subtitle the viewer put there is kept and not claimed', () async {
    final movie = await downloaded('tt1', info);
    final own = File('${File(movie.path).parent.path}/tt1 (2020).fr.srt');
    await own.writeAsString('mine');
    start([movie]);
    await settleUntil(() => entry('tt1').subtitles != null);
    expect(entry('tt1').subtitles, ['tt1 (2020).2_English.srt']);
    expect(await own.readAsString(), 'mine');
  });

  test('nothing is fetched while automatic downloads are held', () async {
    start([await downloaded('tt1', info)], hold: BackgroundHold.mobileData);
    await settle();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(engine.sources, isEmpty);
    expect(entry('tt1').subtitles, isNull);
  });

  test('what is playing gets its own at once, others wait', () async {
    final playing = await downloaded('tt2', info);
    start([
      await downloaded('tt1', info),
      playing,
    ], hold: BackgroundHold.playback);
    (container.read(playerSessionProvider.notifier) as _Session).open(
      playing.item,
    );
    await settleUntil(() => entry('tt2').subtitles != null);
    await settle();
    expect(entry('tt2').subtitles, hasLength(2));
    expect(entry('tt1').subtitles, isNull);
  });

  test('a record cannot delete anything but subtitles beside it', () async {
    final movie = await downloaded('tt1', plain);
    final other = File('${root.path}/library/other.srt');
    await other.writeAsString('other');
    start(const []);
    await deleteLibraryFile(
      movie.withSubtitles(['../other.srt']),
      others: const [],
      root: '${root.path}/library',
    );
    expect(await other.exists(), isTrue);
  });
}
