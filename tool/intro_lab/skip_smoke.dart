// Checks the app's own audio path end to end inside a real app bundle: the
// bundled FFmpeg (sentorr_media_libs) decodes two episodes' openings through
// lib/skip's FFI decoder, then fingerprints and matches them.
//
//   flutter build macos --profile -t tool/intro_lab/skip_smoke.dart
//   SKIP_SMOKE_A=/path/S01E02.mkv SKIP_SMOKE_B=/path/S01E03.mkv \
//     build/macos/Build/Products/Profile/Sentorr.app/Contents/MacOS/Sentorr
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:sentorr/app/bootstrap.dart';
import 'package:sentorr/skip/detect/chromaprint.dart';
import 'package:sentorr/skip/detect/ffmpeg_audio.dart';
import 'package:sentorr/skip/detect/season_match.dart';

Future<void> main() async {
  final env = Platform.environment;
  final a = env['SKIP_SMOKE_A'], b = env['SKIP_SMOKE_B'];
  if (a == null || b == null) {
    stderr.writeln('Set SKIP_SMOKE_A and SKIP_SMOKE_B to two episodes.');
    exit(64);
  }
  // Keeps the window hidden, as the other harnesses do.
  final root = await Directory.systemTemp.createTemp('sentorr-skip-smoke-');
  await AppRuntime.initialize(
    rootDirectory: root,
    configureLoginStartup: false,
  );
  runApp(const SizedBox.shrink());

  final watch = Stopwatch()..start();
  final pcmA = await decodeAudio(a, 0, 600);
  final pcmB = await decodeAudio(b, 0, 600);
  final decodeMs = watch.elapsedMilliseconds;
  final intro = sharedWithSeason(PrintWindow(fingerprint(pcmB), 0), [
    PrintWindow(fingerprint(pcmA), 0),
  ], maxSeconds: 150);
  print(
    'SKIP_SMOKE: ${jsonEncode({
      'decodedSeconds': [pcmA.length / sampleRate, pcmB.length / sampleRate],
      'decodeMs': decodeMs,
      'totalMs': watch.elapsedMilliseconds,
      'introB': intro == null ? null : [intro.aStart, intro.aEnd],
    })}',
  );
  exit(0);
}
