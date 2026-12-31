import 'dart:async';
import 'dart:ffi';

import 'package:logging/logging.dart';
import 'package:media_kit/ffi/ffi.dart';
import 'package:media_kit/generated/libmpv/bindings.dart' as mpv;
import 'package:media_kit/media_kit.dart';

final _log = Logger('sentorr.player.video');

/// Runs [onPreloaded] after mpv has opened a file and knows its tracks, but
/// before it starts any decoder. mpv waits for it, so the video can be set up
/// for its format without a visible restart.
///
/// The hook lives on its own mpv client, leaving MediaKit's event queue alone.
/// It is polled only while a file loads, which MediaKit's load hooks announce.
class VideoPreloadHook {
  VideoPreloadHook(this.native, this.onPreloaded) {
    _client = native.mpv.mpv_create_client(native.ctx, nullptr);
    if (_client == nullptr) {
      _log.warning('Could not follow video formats: no mpv client');
      return;
    }
    // Only hooks matter here; other events would pile up between files.
    for (var id = 2; id <= 25; id++) {
      if (id != mpv.mpv_event_id.MPV_EVENT_HOOK) {
        native.mpv.mpv_request_event(_client, id, 0);
      }
    }
    final name = 'on_preloaded'.toNativeUtf8();
    try {
      final result = native.mpv.mpv_hook_add(_client, 0, name.cast(), 0);
      if (result < 0) {
        _log.warning('Could not follow video formats: mpv error $result');
        dispose();
        return;
      }
    } finally {
      calloc.free(name);
    }
    native.onLoadHooks.add(_loading);
    native.onUnloadHooks.add(_unloading);
  }

  /// Playback must never wait on a stuck configuration change for longer.
  static const timeout = Duration(seconds: 3);

  final NativePlayer native;

  /// Told when [timeout] has passed and the file loads without it.
  final Future<void> Function(bool Function() expired) onPreloaded;
  Pointer<mpv.mpv_handle> _client = nullptr;
  Timer? _poll;

  Future<void> _loading() async {
    if (_client == nullptr) return;
    _poll ??= Timer.periodic(const Duration(milliseconds: 8), (_) => _check());
  }

  Future<void> _unloading() async {
    // Answers a hook that arrived since the last check.
    _check();
    _poll?.cancel();
    _poll = null;
  }

  void _check() {
    while (_client != nullptr) {
      final event = native.mpv.mpv_wait_event(_client, 0).ref;
      if (event.event_id == mpv.mpv_event_id.MPV_EVENT_NONE) return;
      if (event.event_id != mpv.mpv_event_id.MPV_EVENT_HOOK) continue;
      unawaited(_run(event.data.cast<mpv.mpv_event_hook>().ref.id));
    }
  }

  Future<void> _run(int id) async {
    var expired = false;
    try {
      await onPreloaded(() => expired).timeout(timeout);
    } catch (error, stack) {
      _log.warning('Could not set up video for its format', error, stack);
    } finally {
      expired = true;
      if (_client != nullptr) native.mpv.mpv_hook_continue(_client, id);
    }
  }

  /// mpv drops the hook, answered or not, along with its client.
  void dispose() {
    _poll?.cancel();
    _poll = null;
    native.onLoadHooks.remove(_loading);
    native.onUnloadHooks.remove(_unloading);
    if (_client == nullptr) return;
    native.mpv.mpv_destroy(_client);
    _client = nullptr;
  }
}
