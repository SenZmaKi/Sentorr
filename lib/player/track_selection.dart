import 'package:media_kit/media_kit.dart';

/// MediaKit reports requested tracks, which can differ from mpv's selection
/// even for explicit IDs. Prefer the native selection for display and
/// for moving.
Future<AudioTrack?> resolveAudioSelection(
  AudioTrack reported,
  List<AudioTrack> tracks, {
  required Future<String?> Function() readNativeId,
}) async {
  var id = reported.id;
  try {
    id = await readNativeId() ?? id;
  } on Object {
    return null;
  }
  if (id == 'no') return AudioTrack.no();
  return tracks.where((t) => t.id != 'auto' && t.id == id).firstOrNull;
}
