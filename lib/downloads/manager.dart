import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../app/services.dart';
import '../shared/persistence/json_file_store.dart';
import '../settings/notifier.dart';
import '../torrents/engine.dart';
import 'background_hold.dart';
import 'models.dart';
import 'queue.dart';
import 'repository.dart';
import 'torrents.dart';

final _log = Logger('sentorr.downloads');

/// The download queue, polled each second while the app runs. Bootstrap
/// initializes it and awaits its writes on shutdown.
final downloadQueueProvider = Provider<DownloadQueue>((ref) {
  final queue = DownloadQueue(
    EngineTorrents(ref.watch(torrentEngineProvider)),
    DownloadRepository(
      JsonFileStore(ref.watch(appPathsProvider).downloadsFile),
    ),
  );
  ref.listen(
    settingsProvider.select((s) => s.downloads),
    (_, next) => unawaited(
      queue
          .configure(next.queue)
          .catchError(
            (Object e, StackTrace s) =>
                _log.warning('Could not apply download settings', e, s),
          ),
    ),
  );
  ref.listen(
    backgroundHoldProvider,
    (_, hold) => unawaited(queue.holdBackground(hold?.name)),
    fireImmediately: true,
  );
  final timer = Timer.periodic(
    const Duration(seconds: 1),
    (_) => unawaited(
      queue.tick().catchError(
        (Object e, StackTrace s) =>
            _log.warning('Could not update downloads', e, s),
      ),
    ),
  );
  ref.onDispose(() {
    timer.cancel();
    unawaited(queue.dispose());
  });
  return queue;
});

/// Every download, newest state first published.
final downloadsProvider = StreamProvider<List<DownloadItem>>((ref) async* {
  final queue = ref.watch(downloadQueueProvider);
  yield queue.items;
  yield* queue.changes;
});
