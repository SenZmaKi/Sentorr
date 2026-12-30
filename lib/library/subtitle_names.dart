import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:torrent_stream/torrent_stream.dart';

import 'layout.dart';

/// What each of [sidecars] is called beside the downloaded [video], by index
/// in the torrent: `Movie (2024).2_English.srt`, so any player finds them.
/// [torrentVideo] is the video's own path in the torrent, whose name most
/// subtitles repeat before their language.
Map<int, String> subtitleNames(
  Iterable<TorrentStreamFile> sidecars, {
  required String video,
  required String torrentVideo,
}) {
  final stem = p.basenameWithoutExtension(video);
  final original = p.basenameWithoutExtension(torrentVideo).toLowerCase();
  final names = <int, String>{}, taken = <String>{};
  for (final file in sidecars) {
    var label = p.basenameWithoutExtension(file.path);
    if (label.toLowerCase().startsWith(original)) {
      label = label.substring(original.length);
    }
    label = label.replaceFirst(RegExp(r'^[\s._-]+'), '');
    // The language usually comes last, so a long name loses its start.
    if (label.length > 60) label = label.substring(label.length - 60);
    final base = label.isEmpty ? stem : '$stem.${safeName(label)}';
    var name = '$base.srt';
    for (var n = 2; !taken.add(name.toLowerCase()); n++) {
      name = '$base $n.srt';
    }
    names[file.index] = name;
  }
  return names;
}

/// Subtitles saved beside [video], by Sentorr or the viewer, in name order.
Future<List<File>> subtitlesBeside(String video) async {
  final stem = p.basenameWithoutExtension(video).toLowerCase();
  final folder = File(video).parent;
  if (!await folder.exists()) return const [];
  return [
    await for (final file in folder.list())
      if (file is File)
        if (p.basename(file.path).toLowerCase() case final name
            when name.endsWith('.srt') && name.startsWith('$stem.'))
          file,
  ]..sort((a, b) => a.path.compareTo(b.path));
}

/// How the player lists [subtitle] of [video]: what tells it from others.
String savedSubtitleLabel(String subtitle, String video) {
  final name = p.basenameWithoutExtension(subtitle);
  final stem = p.basenameWithoutExtension(video);
  return name.length > stem.length + 1
      ? name.substring(stem.length + 1)
      : 'Subtitles';
}
