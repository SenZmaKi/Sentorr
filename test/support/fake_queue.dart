import 'dart:io';

import 'package:sentorr/downloads/models.dart';
import 'package:sentorr/downloads/queue.dart';
import 'package:sentorr/downloads/repository.dart';
import 'package:sentorr/shared/persistence/json_file_store.dart';

import 'fake_download_torrents.dart';

/// A queue holding [held] as they are, with no engine behind them.
class FakeQueue extends DownloadQueue {
  FakeQueue(Directory root, [List<DownloadItem> held = const []])
    : held = [...held],
      super(
        FakeTorrents(),
        DownloadRepository(JsonFileStore(File('${root.path}/q.json'))),
      );

  List<DownloadItem> held;
  final resumed = <String>[];
  final cancelled = <String>[];

  /// Runs as a cancel reaches the queue, before it takes effect.
  void Function(String id)? onCancel;

  @override
  List<DownloadItem> get items => held;

  void put(DownloadItem item) =>
      held = [for (final i in held) i.id == item.id ? item : i];

  /// Jobs asked for; none is held, as if removed again at once.
  final enqueued = <TorrentDownloadJob>[];

  @override
  Future<String> enqueue(
    TorrentDownloadJob job, {
    bool Function()? cancelled,
    bool paused = false,
  }) async {
    enqueued.add(job);
    return 'new-${enqueued.length}';
  }

  final paused = <String>[];

  /// Downloads whose pause fails.
  final unpausable = <String>{};

  @override
  Future<void> pause(String id) async {
    if (unpausable.contains(id)) throw StateError('Could not pause');
    paused.add(id);
  }

  @override
  Future<void> resume(String id) async => resumed.add(id);

  @override
  Future<void> cancel(String id, {bool deleteFiles = false}) async {
    cancelled.add(id);
    onCancel?.call(id);
    held = [
      for (final i in held)
        i.id == id && !i.hasFinishedDownloading
            ? i.withStatus(DownloadStatus.cancelled)
            : i,
    ];
  }
}
