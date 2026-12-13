// Decodes a window of a file's audio with the bundled FFmpeg: `amovie`
// opens and decodes the default audio stream, resampled to Chromaprint's
// 11025 Hz mono 16-bit.
import 'dart:ffi';
import 'dart:isolate';
import 'dart:typed_data';

import '../../shared/ffmpeg/ffmpeg.dart';
import 'chromaprint.dart' show sampleRate;

export '../../shared/ffmpeg/ffmpeg.dart' show FfmpegException;

/// Mono 16-bit PCM at [sampleRate] for [seconds] from [start] of [source],
/// a file path or URL, decoded on a background isolate. Throws
/// [FfmpegException] when FFmpeg is missing, mismatched or fails.
Future<Int16List> decodeAudio(String source, double start, double seconds) {
  final libraries = ffmpegLibraries();
  return Isolate.run(() {
    final samples = BytesBuilder(copy: false);
    runFilterGraph(
      libraries,
      'amovie=filename=${ffmpegFilterValue(source)}'
      ':streams=da:seek_point=$start,atrim=duration=$seconds,'
      'aresample=$sampleRate,'
      'aformat=sample_fmts=s16:channel_layouts=mono,abuffersink@out',
      (frame) {
        samples.add(
          Uint8List.fromList(frame.data[0].asTypedList(frame.nbSamples * 2)),
        );
        return true;
      },
    );
    final bytes = samples.takeBytes();
    return bytes.buffer.asInt16List(bytes.offsetInBytes, bytes.length ~/ 2);
  });
}
