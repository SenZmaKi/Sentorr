import 'dart:convert';
import 'dart:io';

import 'package:logging/logging.dart';

import '../library/subtitle_names.dart';
import '../player/stream/offline_source.dart';
import 'service.dart';

final _log = Logger('sentorr.sync.subtitles');

/// Most a device sends for one video, well above what real ones have, so a
/// folder of odd files can't fill the other device's memory.
const _maxBytes = 8 << 20;

/// The subtitles beside the finished download [video], for a paired device
/// playing it. Files it can't read or has no room for are left out.
Future<Map<String, dynamic>> encodeSubtitles(String video) async {
  final sent = <Map<String, String>>[];
  var total = 0;
  for (final file in await subtitlesBeside(video)) {
    try {
      final size = await file.length();
      if (size == 0) continue;
      if (total + size > _maxBytes) {
        _log.info('Not sending ${file.path}: $size bytes is over the limit');
        continue;
      }
      // As bytes: subtitles are often not UTF-8, which the player detects.
      sent.add({
        'label': savedSubtitleLabel(file.path, video),
        'data': base64Encode(await file.readAsBytes()),
      });
      total += size;
    } on FileSystemException catch (error) {
      _log.info('Not sending ${file.path}: ${error.message}');
    }
  }
  return {'files': sent};
}

/// What [encodeSubtitles] sent, without entries that make no sense.
List<PeerSubtitle> decodeSubtitles(Map<String, dynamic> json) {
  final subtitles = <PeerSubtitle>[];
  if (json['files'] case final List<dynamic> files) {
    for (final file in files) {
      if (file case {'label': final String label, 'data': final String data}) {
        try {
          subtitles.add((label: label, bytes: base64Decode(data)));
        } on FormatException catch (error) {
          _log.info('Skipping subtitles "$label": ${error.message}');
        }
      }
    }
  }
  return subtitles;
}

/// [itemId]'s subtitles from [deviceId]; none when it can't send them, which
/// never holds up the video.
Future<List<PeerSubtitle>> fetchPeerSubtitles(
  SyncService service,
  String deviceId,
  String itemId,
) async {
  final route = service.proxy.route(deviceId);
  if (route == null) return const [];
  try {
    return decodeSubtitles(
      await service.client.call(
        route.address,
        route.fingerprint,
        '/v1/subtitles/$itemId',
      ),
    );
  } on Object catch (error) {
    // Builds from before subtitles were shared answer 404.
    _log.info('No subtitles for $itemId from the device: $error');
    return const [];
  }
}
