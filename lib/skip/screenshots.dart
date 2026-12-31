import 'dart:ffi';

import 'package:media_kit/ffi/ffi.dart';
import 'package:media_kit/generated/libmpv/bindings.dart' as mpv;
import 'package:media_kit/media_kit.dart';

import 'detect/frames.dart';

/// Asks the playing player for its current frame and measures greyness in
/// mpv's buffer, without copying or encoding it.
///
/// Requests are asynchronous on a separate mpv client, so MediaKit's event
/// queue is untouched and the caller never waits on the frame readback.
/// Measured on macOS: one request every 5 s of video costs no visible
/// playback (0–2 dropped frames in 4 minutes at every 3 s).
class FrameSampler {
  FrameSampler(this.native, {this.canSample}) {
    _client = native.mpv.mpv_create_client(native.ctx, nullptr);
  }

  final NativePlayer native;
  final bool Function()? canSample;
  Pointer<mpv.mpv_handle> _client = nullptr;
  final _pending = <int, Duration>{};
  var _nextId = 1;

  bool get available => _client != nullptr && (canSample?.call() ?? true);

  /// Whether a frame is still on its way.
  bool get busy => _pending.isNotEmpty;

  /// Requests the frame shown at [position]; [poll] returns it later.
  void request(Duration position) {
    if (!available || busy) return;
    final id = _nextId++;
    final argv = calloc<Pointer<Utf8>>(3);
    argv[0] = 'screenshot-raw'.toNativeUtf8();
    argv[1] = 'video'.toNativeUtf8();
    argv[2] = nullptr;
    try {
      if (native.mpv.mpv_command_async(_client, id, argv.cast()) >= 0) {
        _pending[id] = position;
      }
    } finally {
      calloc.free(argv[0]);
      calloc.free(argv[1]);
      calloc.free(argv);
    }
  }

  /// Frames that arrived since the last call, with the positions requested.
  List<(Duration, FrameStats)> poll() {
    final ready = <(Duration, FrameStats)>[];
    while (_client != nullptr) {
      final event = native.mpv.mpv_wait_event(_client, 0).ref;
      if (event.event_id == mpv.mpv_event_id.MPV_EVENT_NONE) break;
      if (event.event_id != mpv.mpv_event_id.MPV_EVENT_COMMAND_REPLY) continue;
      final position = _pending.remove(event.reply_userdata);
      if (!available || position == null || event.error < 0) continue;
      // mpv_event_command begins with its result node, freed by mpv on the
      // next wait.
      final stats = _measure(event.data.cast<mpv.mpv_node>());
      if (stats != null) ready.add((position, stats));
    }
    return ready;
  }

  FrameStats? _measure(Pointer<mpv.mpv_node> node) {
    if (node.ref.format != mpv.mpv_format.MPV_FORMAT_NODE_MAP) return null;
    int? width, height, stride;
    Pointer<mpv.mpv_byte_array>? data;
    final map = node.ref.u.list.ref;
    for (var i = 0; i < map.num; i++) {
      final value = map.values[i];
      switch (map.keys[i].cast<Utf8>().toDartString()) {
        case 'w':
          width = value.u.int64;
        case 'h':
          height = value.u.int64;
        case 'stride':
          stride = value.u.int64;
        case 'data':
          data = value.u.ba;
      }
    }
    if (width == null || height == null || stride == null || data == null) {
      return null;
    }
    final bytes = data.ref.data.cast<Uint8>().asTypedList(data.ref.size);
    return FrameStats.ofBgra(bytes, width, height, stride);
  }

  void dispose() {
    if (_client == nullptr) return;
    native.mpv.mpv_destroy(_client);
    _client = nullptr;
    _pending.clear();
  }
}
