import 'dart:async';
import 'dart:ffi';

import 'package:logging/logging.dart';
import 'package:media_kit/ffi/ffi.dart';
import 'package:media_kit/generated/libmpv/bindings.dart' as mpv;
import 'package:media_kit/media_kit.dart';

final _log = Logger('sentorr.player.properties');

/// Reads mpv properties without waiting on mpv.
///
/// [NativePlayer.getProperty] holds the calling thread until mpv's playback
/// loop gets to it. On Android that thread also makes the video's surface and
/// takes its frames, so a batch of such reads can hold up the video itself.
/// Requests here are asynchronous, on a separate client that leaves MediaKit's
/// event queue alone.
class PropertyReader {
  PropertyReader(this.native);

  /// How long an unanswered request may keep the client open after [dispose];
  /// MediaKit ends mpv itself 5 s after its player closes.
  static const _drain = Duration(seconds: 2);
  static const _interval = Duration(milliseconds: 16);

  final NativePlayer native;
  Pointer<mpv.mpv_handle> _client = nullptr;
  final _pending = <int, Completer<String>>{};
  final _closing = Stopwatch();
  Timer? _poll;
  var _nextId = 1;
  bool _closed = false, _failed = false;

  /// The value of [property], or empty when mpv has none.
  Future<String> read(String property) async {
    await native.waitForPlayerInitialization;
    if (!_open()) return '';
    final id = _nextId++;
    final name = property.toNativeUtf8();
    try {
      final result = native.mpv.mpv_get_property_async(
        _client,
        id,
        name.cast(),
        mpv.mpv_format.MPV_FORMAT_STRING,
      );
      if (result < 0) return '';
    } finally {
      calloc.free(name);
    }
    final reply = _pending[id] = Completer<String>();
    _poll ??= Timer.periodic(_interval, (_) => _check());
    return reply.future;
  }

  bool _open() {
    if (_closed || _failed || native.disposed) return false;
    if (_client != nullptr) return true;
    _client = native.mpv.mpv_create_client(native.ctx, nullptr);
    if (_client == nullptr) {
      _failed = true;
      _log.warning('Could not read player stats: no mpv client');
      return false;
    }
    // Only replies matter here; other events would pile up between reads.
    for (var id = 2; id <= 25; id++) {
      if (id != mpv.mpv_event_id.MPV_EVENT_GET_PROPERTY_REPLY) {
        native.mpv.mpv_request_event(_client, id, 0);
      }
    }
    return true;
  }

  void _check() {
    while (true) {
      final event = native.mpv.mpv_wait_event(_client, 0).ref;
      if (event.event_id == mpv.mpv_event_id.MPV_EVENT_NONE) break;
      if (event.event_id != mpv.mpv_event_id.MPV_EVENT_GET_PROPERTY_REPLY) {
        continue;
      }
      _pending.remove(event.reply_userdata)?.complete(_value(event));
    }
    if (_closed && (_pending.isEmpty || _closing.elapsed > _drain)) {
      _destroy();
    } else if (_pending.isEmpty) {
      _poll?.cancel();
      _poll = null;
    }
  }

  /// mpv owns the text and frees it on the next wait.
  String _value(mpv.mpv_event event) {
    if (event.error < 0) return '';
    final property = event.data.cast<mpv.mpv_event_property>().ref;
    if (property.format != mpv.mpv_format.MPV_FORMAT_STRING) return '';
    return property.data.cast<Pointer<Utf8>>().value.toDartString();
  }

  /// Closing a client waits for its replies, so they are collected first.
  void dispose() {
    if (_closed) return;
    _closed = true;
    _closing.start();
    if (_client != nullptr && _pending.isEmpty) _destroy();
  }

  void _destroy() {
    _poll?.cancel();
    _poll = null;
    native.mpv.mpv_destroy(_client);
    _client = nullptr;
    for (final reply in _pending.values) {
      reply.complete('');
    }
    _pending.clear();
  }
}
