// The FFmpeg bundled beside libmpv (sentorr_media_libs), driven through
// filter graphs: a `movie`/`amovie` source opens, seeks and decodes, the
// graph converts, and a buffersink hands frames to Dart. Only the head of
// AVFrame, stable across FFmpeg versions, is read here.
import 'dart:ffi';
import 'dart:io';

import 'package:media_kit/ffi/ffi.dart';

/// FFmpeg major versions the bindings were written against.
const _avutilMajor = 61, _avfilterMajor = 12;

class FfmpegException implements Exception {
  const FfmpegException(this.message);
  final String message;

  @override
  String toString() => 'FfmpegException: $message';
}

/// The bundled libraries as the platform names them. Resolve on the main
/// isolate and pass to workers: they need the app's executable path.
(String avutil, String avfilter) ffmpegLibraries() {
  if (Platform.isMacOS) {
    final frameworks =
        '${File(Platform.resolvedExecutable).parent.parent.path}/Frameworks';
    return (
      '$frameworks/Avutil.framework/Avutil',
      '$frameworks/Avfilter.framework/Avfilter',
    );
  }
  if (Platform.isWindows) {
    return ('avutil-$_avutilMajor.dll', 'avfilter-$_avfilterMajor.dll');
  }
  if (Platform.isLinux) {
    return ('libavutil.so.$_avutilMajor', 'libavfilter.so.$_avfilterMajor');
  }
  return ('libavutil.so', 'libavfilter.so');
}

/// Backslash-escapes [value] for a filter option inside a filter graph, so
/// paths and URLs with `:` `,` `'` and the like pass through intact.
String ffmpegFilterValue(String value) =>
    _escape(_escape(value, r"\:'"), r"\'[],;");

String _escape(String value, String special) => value.replaceAllMapped(
  RegExp('[${RegExp.escape(special)}]'),
  (m) => '\\${m[0]}',
);

/// The leading fields of AVFrame, unchanged across FFmpeg versions.
final class FrameHead extends Struct {
  @Array(8)
  external Array<Pointer<Uint8>> data;
  @Array(8)
  external Array<Int32> linesize;
  external Pointer<Pointer<Uint8>> extendedData;
  @Int32()
  external int width;
  @Int32()
  external int height;
  @Int32()
  external int nbSamples;
}

/// Runs [description], a closed filter graph ending in `buffersink@out` or
/// `abuffersink@out`, calling [onFrame] for each frame until it returns
/// false or the graph ends. The frame is only valid during the call.
void runFilterGraph(
  (String, String) libraries,
  String description,
  bool Function(FrameHead frame) onFrame,
) {
  final ff = _Ffmpeg.open(libraries);
  final graph = calloc<Pointer<Void>>()..value = ff.graphAlloc();
  final inputs = calloc<Pointer<Void>>(), outputs = calloc<Pointer<Void>>();
  final text = description.toNativeUtf8();
  final sinkName =
      (description.contains('abuffersink@out')
              ? 'abuffersink@out'
              : 'buffersink@out')
          .toNativeUtf8();
  final frame = calloc<Pointer<FrameHead>>()..value = ff.frameAlloc();
  try {
    _check(ff.graphParse(graph.value, text, inputs, outputs), 'parse');
    _check(ff.graphConfig(graph.value, nullptr), 'configure');
    final sink = ff.graphGetFilter(graph.value, sinkName);
    if (sink == nullptr) throw const FfmpegException('no sink');
    while (true) {
      final status = ff.sinkGetFrame(sink, frame.value);
      if (status == _averrorEof) break;
      _check(status, 'decode');
      final more = onFrame(frame.value.ref);
      ff.frameUnref(frame.value);
      if (!more) break;
    }
  } finally {
    ff.frameFree(frame);
    ff.inOutFree(inputs);
    ff.inOutFree(outputs);
    ff.graphFree(graph);
    for (final p in [inputs, outputs, text, sinkName]) {
      calloc.free(p);
    }
    calloc.free(graph);
    calloc.free(frame);
  }
}

/// AVERROR_EOF: FFERRTAG('E','O','F',' ').
const _averrorEof = -541478725;

void _check(int status, String step) {
  if (status < 0) throw FfmpegException('$step failed with error $status');
}

typedef _GraphParse = int Function(
  Pointer<Void>,
  Pointer<Utf8>,
  Pointer<Pointer<Void>>,
  Pointer<Pointer<Void>>,
);

class _Ffmpeg {
  _Ffmpeg(DynamicLibrary avutil, DynamicLibrary avfilter)
    : avutilVersion = avutil.lookupFunction<Uint32 Function(), int Function()>(
        'avutil_version',
      ),
      avfilterVersion = avfilter
          .lookupFunction<Uint32 Function(), int Function()>(
            'avfilter_version',
          ),
      frameAlloc = avutil
          .lookupFunction<
            Pointer<FrameHead> Function(),
            Pointer<FrameHead> Function()
          >('av_frame_alloc'),
      frameUnref = avutil
          .lookupFunction<
            Void Function(Pointer<FrameHead>),
            void Function(Pointer<FrameHead>)
          >('av_frame_unref'),
      frameFree = avutil
          .lookupFunction<
            Void Function(Pointer<Pointer<FrameHead>>),
            void Function(Pointer<Pointer<FrameHead>>)
          >('av_frame_free'),
      graphAlloc = avfilter
          .lookupFunction<Pointer<Void> Function(), Pointer<Void> Function()>(
            'avfilter_graph_alloc',
          ),
      graphParse = avfilter
          .lookupFunction<
            Int32 Function(
              Pointer<Void>,
              Pointer<Utf8>,
              Pointer<Pointer<Void>>,
              Pointer<Pointer<Void>>,
            ),
            _GraphParse
          >('avfilter_graph_parse2'),
      graphConfig = avfilter
          .lookupFunction<
            Int32 Function(Pointer<Void>, Pointer<Void>),
            int Function(Pointer<Void>, Pointer<Void>)
          >('avfilter_graph_config'),
      graphGetFilter = avfilter
          .lookupFunction<
            Pointer<Void> Function(Pointer<Void>, Pointer<Utf8>),
            Pointer<Void> Function(Pointer<Void>, Pointer<Utf8>)
          >('avfilter_graph_get_filter'),
      sinkGetFrame = avfilter
          .lookupFunction<
            Int32 Function(Pointer<Void>, Pointer<FrameHead>),
            int Function(Pointer<Void>, Pointer<FrameHead>)
          >('av_buffersink_get_frame'),
      inOutFree = avfilter
          .lookupFunction<
            Void Function(Pointer<Pointer<Void>>),
            void Function(Pointer<Pointer<Void>>)
          >('avfilter_inout_free'),
      graphFree = avfilter
          .lookupFunction<
            Void Function(Pointer<Pointer<Void>>),
            void Function(Pointer<Pointer<Void>>)
          >('avfilter_graph_free');

  /// Opens once per isolate and checks the versions the bindings expect.
  static _Ffmpeg open((String, String) libraries) => _opened ??= () {
    final DynamicLibrary avutil, avfilter;
    try {
      avutil = DynamicLibrary.open(libraries.$1);
      avfilter = DynamicLibrary.open(libraries.$2);
    } on ArgumentError catch (error) {
      throw FfmpegException('bundled FFmpeg not found: $error');
    }
    final ff = _Ffmpeg(avutil, avfilter);
    final versions = (ff.avutilVersion() >> 16, ff.avfilterVersion() >> 16);
    if (versions != (_avutilMajor, _avfilterMajor)) {
      throw FfmpegException(
        'unsupported FFmpeg: avutil ${versions.$1}, avfilter ${versions.$2}',
      );
    }
    return ff;
  }();
  static _Ffmpeg? _opened;

  final int Function() avutilVersion, avfilterVersion;
  final Pointer<FrameHead> Function() frameAlloc;
  final void Function(Pointer<FrameHead>) frameUnref;
  final void Function(Pointer<Pointer<FrameHead>>) frameFree;
  final Pointer<Void> Function() graphAlloc;
  final _GraphParse graphParse;
  final int Function(Pointer<Void>, Pointer<Void>) graphConfig;
  final Pointer<Void> Function(Pointer<Void>, Pointer<Utf8>) graphGetFilter;
  final int Function(Pointer<Void>, Pointer<FrameHead>) sinkGetFrame;
  final void Function(Pointer<Pointer<Void>>) inOutFree, graphFree;
}
