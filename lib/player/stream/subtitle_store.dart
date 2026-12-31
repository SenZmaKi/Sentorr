import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;

import '../../app/services.dart';
import '../../library/layout.dart';

final _log = Logger('sentorr.player.subtitles');

final subtitleStoreProvider = Provider(
  (ref) => SubtitleStore(ref.watch(appPathsProvider).directory('subtitles')),
);

/// Why a chosen file cannot be used, in words for the viewer.
class SubtitleProblem implements Exception {
  const SubtitleProblem(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Keeps copies of the subtitle files a viewer loads. The original may be a
/// temporary copy, as on Android, or out of reach once the app restarts, as
/// in the macOS sandbox.
class SubtitleStore {
  const SubtitleStore(this.directory, {this.maxFiles = 200});

  /// Formats drawn as text. Picture subtitles, such as `.sup`, have none.
  static const extensions = ['srt', 'ass', 'ssa', 'vtt', 'sub'];

  /// Subtitles are small; some carry fonts.
  static const maxBytes = 10 * 1024 * 1024;

  final Directory directory;

  /// As many as titles whose track choices are remembered.
  final int maxFiles;

  /// Copies the file [name], read from [path] or else given as [bytes], and
  /// returns the copy's path. Throws [SubtitleProblem] when it is unusable.
  Future<String> keep(String name, {String? path, Uint8List? bytes}) async {
    final extension = p.extension(name).toLowerCase();
    if (!extensions.contains(extension.replaceFirst('.', ''))) {
      throw const SubtitleProblem('That isn’t a supported subtitle file');
    }
    final content = bytes ?? await _read(path);
    if (content.isEmpty) throw const SubtitleProblem('That file is empty');
    if (content.length > maxBytes) throw _tooLarge;
    // `.sub` is also VobSub, whose subtitles are pictures.
    if (content.length > 3 &&
        content[0] == 0 &&
        content[1] == 0 &&
        content[2] == 1 &&
        content[3] == 0xBA) {
      throw const SubtitleProblem('Picture subtitles can’t be shown');
    }
    // By content, so loading a file again finds its copy.
    final folder = sha256.convert(content).toString().substring(0, 16);
    final file = File(
      p.join(
        directory.path,
        folder,
        '${safeName(p.basenameWithoutExtension(name))}$extension',
      ),
    );
    await file.parent.create(recursive: true);
    await file.writeAsBytes(content, flush: true);
    await _trim();
    return file.path;
  }

  static const _tooLarge = SubtitleProblem('That file is too large');

  Future<Uint8List> _read(String? path) async {
    if (path == null) throw const SubtitleProblem('Couldn’t read that file');
    final file = File(path);
    if (await file.length() > maxBytes) throw _tooLarge;
    return file.readAsBytes();
  }

  /// Drops the copies loaded longest ago.
  Future<void> _trim() async {
    try {
      final files = [
        await for (final entry in directory.list(recursive: true))
          if (entry is File) (file: entry, at: (await entry.stat()).modified),
      ];
      if (files.length <= maxFiles) return;
      files.sort((a, b) => b.at.compareTo(a.at));
      for (final old in files.skip(maxFiles)) {
        await old.file.delete();
        // Another name for the same content shares its folder.
        if (await old.file.parent.list().isEmpty) {
          await old.file.parent.delete();
        }
      }
    } on FileSystemException catch (error) {
      _log.info('Could not remove old subtitle files: ${error.message}');
    }
  }
}
