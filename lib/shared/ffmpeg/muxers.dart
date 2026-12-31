import 'dart:ffi';
import 'dart:io';

import 'package:media_kit/ffi/ffi.dart';

/// The FFmpeg major version of sentorr_media_libs' avformat.
const _avformatMajor = 63;

String _library() {
  if (Platform.isMacOS) {
    return '${File(Platform.resolvedExecutable).parent.parent.path}'
        '/Frameworks/Avformat.framework/Avformat';
  }
  if (Platform.isWindows) return 'avformat-$_avformatMajor.dll';
  if (Platform.isLinux) return 'libavformat.so.$_avformatMajor';
  return 'libavformat.so';
}

/// Whether the bundled FFmpeg can write [name]. Its builds leave most muxers
/// out, and mpv only finds one missing once it plays. Throws an
/// [ArgumentError] when the library cannot be opened.
bool ffmpegHasMuxer(String name, {String? library}) {
  final guess = DynamicLibrary.open(library ?? _library())
      .lookupFunction<
        Pointer<Void> Function(Pointer<Utf8>, Pointer<Utf8>, Pointer<Utf8>),
        Pointer<Void> Function(Pointer<Utf8>, Pointer<Utf8>, Pointer<Utf8>)
      >('av_guess_format');
  final text = name.toNativeUtf8();
  try {
    return guess(text, nullptr, nullptr) != nullptr;
  } finally {
    calloc.free(text);
  }
}
