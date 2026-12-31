import 'dart:ffi';

import 'package:flutter/services.dart' hide Size;
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/ffi/ffi.dart';

typedef _Create = int Function(
  Pointer<Pointer<Void>> context,
  Pointer<Void> mpv,
  Pointer<_Param> params,
);
typedef _CreateNative = Int Function(
  Pointer<Pointer<Void>>,
  Pointer<Void>,
  Pointer<_Param>,
);
typedef _Render = int Function(Pointer<Void> context, Pointer<_Param> params);
typedef _RenderNative = Int Function(Pointer<Void>, Pointer<_Param>);
typedef _Update = int Function(Pointer<Void> context);
typedef _UpdateNative = Uint64 Function(Pointer<Void>);

final class _Param extends Struct {
  @Int()
  external int type;
  external Pointer<Void> data;
}

/// Stands in for MediaKit's video plugin, which tests do not have: mpv renders
/// into memory, for every player there is, with no widget or window.
class NativeVideoOutput {
  NativeVideoOutput(String libmpv) : _mpv = DynamicLibrary.open(libmpv) {
    _messenger.setMockMethodCallHandler(_channel, (call) async {
      final handle = int.parse((call.arguments as Map)['handle'] as String);
      switch (call.method) {
        case 'VideoOutputManager.Create':
          _contexts[handle] = _create(handle);
          await _resize(handle, 0, 0);
        case 'VideoOutputManager.SetSize':
          await _resize(handle, 16, 9);
        case 'VideoOutputManager.Dispose':
          final context = _contexts.remove(handle);
          if (context != null) _free(context);
      }
      return null;
    });
  }

  static const _channel = MethodChannel('com.alexmercerind/media_kit_video');
  static const width = 64, height = 36;
  final DynamicLibrary _mpv;
  final _contexts = <int, Pointer<Void>>{};

  TestDefaultBinaryMessenger get _messenger =>
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  late final _free = _mpv
      .lookupFunction<
        Void Function(Pointer<Void>),
        void Function(Pointer<Void>)
      >('mpv_render_context_free');
  late final _render = _mpv.lookupFunction<_RenderNative, _Render>(
    'mpv_render_context_render',
  );
  late final _update = _mpv.lookupFunction<_UpdateNative, _Update>(
    'mpv_render_context_update',
  );

  /// How many players have an output.
  int get outputs => _contexts.length;

  /// The [frame] of the only player there is.
  List<int>? get shown => frame(_contexts.keys.single);

  Pointer<Void> _create(int handle) => using((arena) {
    final params = arena<_Param>(2);
    params[0]
      ..type =
          1 // MPV_RENDER_PARAM_API_TYPE
      ..data = 'sw'.toNativeUtf8(allocator: arena).cast();
    params[1].type = 0;
    final context = arena<Pointer<Void>>();
    final result = _mpv.lookupFunction<_CreateNative, _Create>(
      'mpv_render_context_create',
    )(context, Pointer.fromAddress(handle), params);
    if (result < 0) throw StateError('No render context: $result');
    return context.value;
  });

  /// What the plugin sends once it has a texture, and at each new size.
  Future<void> _resize(int handle, int width, int height) =>
      _messenger.handlePlatformMessage(
        _channel.name,
        _channel.codec.encodeMethodCall(
          MethodCall('VideoOutput.Resize', {
            'handle': handle,
            'id': handle,
            'rect': {'left': 0, 'top': 0, 'width': width, 'height': height},
          }),
        ),
        (_) {},
      );

  /// The frame mpv holds for the player at [handle], as grey levels from 0 to
  /// 255; null while it has none.
  List<int>? frame(int handle) {
    final context = _contexts[handle];
    if (context == null) return null;
    _update(context);
    return using((arena) {
      const stride = width * 4;
      final pixels = arena<Uint8>(stride * height);
      final size = arena<Int>(2)
        ..[0] = width
        ..[1] = height;
      final pitch = arena<Size>()..value = stride;
      final params = arena<_Param>(6);
      // MPV_RENDER_PARAM_SW_SIZE and what follows it, then not waiting for a
      // frame's due time, which no display is here to keep.
      final values = <(int, Pointer<Void>)>[
        (17, size.cast()),
        (18, 'rgb0'.toNativeUtf8(allocator: arena).cast()),
        (19, pitch.cast()),
        (20, pixels.cast()),
        (12, (arena<Int>()..value = 0).cast()),
        (0, nullptr),
      ];
      for (final (i, (type, data)) in values.indexed) {
        params[i]
          ..type = type
          ..data = data;
      }
      if (_render(context, params) < 0) return null;
      final grey = [
        for (var i = 0; i < width * height; i++)
          (pixels[i * 4] + pixels[i * 4 + 1] + pixels[i * 4 + 2]) ~/ 3,
      ];
      return grey.every((level) => level == 0) ? null : grey;
    });
  }

  void close() {
    _messenger.setMockMethodCallHandler(_channel, null);
    for (final context in _contexts.values) {
      _free(context);
    }
    _contexts.clear();
  }
}
