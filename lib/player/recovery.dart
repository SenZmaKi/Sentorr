import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../app/services.dart';
import '../settings/streaming_settings.dart';
import '../shared/persistence/json_file_store.dart';
import '../watching/models.dart';

final _log = Logger('sentorr.player.recovery');

/// Device-local active playback, separate from synced watch history.
class PlaybackRecovery {
  PlaybackRecovery(this.store);
  final JsonFileStore store;
  Future<void> Function()? checkpoint;

  /// The saved playback; null when there is none or it cannot be read, so
  /// a damaged checkpoint never blocks startup.
  Future<WatchEntry?> load() async {
    final saved = await store.read();
    try {
      return WatchEntry.fromJson(saved?['active']);
    } catch (error) {
      _log.warning('Ignoring unreadable playback recovery: $error');
      return null;
    }
  }

  Future<void> save(WatchEntry? entry) =>
      store.write({'version': 1, 'active': entry?.toJson()});

  Future<void> flush() async {
    await checkpoint?.call();
    await store.flushed;
  }

  static Duration start(
    WatchEntry entry, {
    StreamingSettings settings = const StreamingSettings(),
  }) => settings.resumePosition(entry.position);
}

final playbackRecoveryProvider = Provider((ref) {
  return PlaybackRecovery(
    JsonFileStore(ref.read(appPathsProvider).playbackRecoveryFile),
  );
});
