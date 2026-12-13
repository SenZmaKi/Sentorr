import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

/// One seek-preview thumbnail: mpv's BGR0 pixels with opaque alpha added.
/// Raw frames skip MediaKit's pure-Dart JPEG encoding and Flutter's decoding
/// of it, about a fifth less CPU per thumbnail (tool/preview_audit).
@immutable
class PreviewFrame {
  const PreviewFrame(this.pixels, this.width, this.height, this.rowBytes);

  final Uint8List pixels;
  final int width, height, rowBytes;

  int get bytes => pixels.length;
}

/// Shows a [PreviewFrame]. Identity-keyed, so evicting the provider for a
/// dropped frame frees exactly its decoded image.
@immutable
class PreviewImage extends ImageProvider<PreviewImage> {
  const PreviewImage(this.frame);

  final PreviewFrame frame;

  @override
  Future<PreviewImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(
    PreviewImage key,
    ImageDecoderCallback decode,
  ) {
    final decoding = _decode();
    final completer = OneFrameImageStreamCompleter(decoding);
    // A hover can close and evict this image before raw decoding finishes.
    // Keep the stream alive until OneFrameImageStreamCompleter has delivered
    // (or reported) the result, then let it dispose normally.
    final handle = completer.keepAlive();
    decoding.then<void>(
      (_) => handle.dispose(),
      onError: (Object error, StackTrace stack) => handle.dispose(),
    );
    return completer;
  }

  Future<ImageInfo> _decode() async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(frame.pixels);
    final descriptor = ui.ImageDescriptor.raw(
      buffer,
      width: frame.width,
      height: frame.height,
      rowBytes: frame.rowBytes,
      pixelFormat: ui.PixelFormat.bgra8888,
    );
    try {
      final codec = await descriptor.instantiateCodec();
      final image = (await codec.getNextFrame()).image;
      codec.dispose();
      return ImageInfo(image: image);
    } finally {
      descriptor.dispose();
      buffer.dispose();
    }
  }

  @override
  bool operator ==(Object other) =>
      other is PreviewImage && identical(other.frame, frame);

  @override
  int get hashCode => identityHashCode(frame);
}
