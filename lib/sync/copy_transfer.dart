import 'dart:convert';
import 'dart:io';

import 'client.dart';
import 'copy_files.dart';
import 'copy_offer.dart';
import 'media_proxy.dart';

/// Fetches [copy] from [route] into [partial], resuming what an earlier
/// attempt left when it was of the same file, then checks the source still
/// holds that file. False when no longer [wanted]; throws when it fails,
/// leaving the partial file to resume from.
Future<bool> transferPeerCopy(
  PeerClient client,
  PeerRoute route,
  PeerCopy copy,
  File partial, {
  required PeerRequest attempt,
  required Duration stall,
  required bool Function() wanted,
  required bool Function() paired,
  required void Function(int have) progress,
}) async {
  await partial.parent.create(recursive: true);
  final buffered = copy.media.bufferedBytes != null;
  final version = buffered ? copy.media.bufferedVersion : copy.media.version;
  if (version == null) {
    throw const PeerException('Update the source device before copying');
  }
  final metadata = File('${partial.path}.json');
  final identity = jsonEncode([
    copy.deviceId,
    version,
    copy.media.size,
    copy.media.release.infoHash,
    copy.media.fileIndex,
  ]);
  final same =
      await metadata.exists() && await metadata.readAsString() == identity;
  if (!same && await partial.exists()) await partial.delete();
  var have = same && await partial.exists() ? await partial.length() : 0;
  await metadata.writeAsString(identity, flush: true);
  if (have >= copy.media.size) have = 0;
  final response = await attempt.wait(
    client
        .open(
          route.address,
          route.fingerprint,
          '/v1/${buffered ? 'buffered' : 'media'}/${copy.media.id}',
          cancellation: attempt,
          headers: {
            HttpHeaders.ifMatchHeader: '"$version"',
            if (buffered) 'x-sentorr-torrent': copy.media.release.infoHash,
            if (have > 0) HttpHeaders.rangeHeader: 'bytes=$have-',
          },
        )
        .timeout(stall),
  );
  if (!wanted()) {
    await discardBody(response);
    return false;
  }
  if (response.statusCode == HttpStatus.ok) {
    have = 0;
  } else if (response.statusCode != HttpStatus.partialContent) {
    await discardBody(response);
    throw PeerException(
      "${copy.deviceName} doesn't have it any more",
      status: response.statusCode,
    );
  }
  final expectedRange = 'bytes $have-${copy.media.size - 1}/${copy.media.size}';
  if (response.headers.value(HttpHeaders.etagHeader) != '"$version"' ||
      (response.statusCode == HttpStatus.partialContent &&
          response.headers.value(HttpHeaders.contentRangeHeader) !=
              expectedRange)) {
    await discardBody(response);
    throw const PeerException('The source file changed; refresh and retry');
  }
  have = await writeCopyBody(
    response,
    partial,
    have: have,
    size: copy.media.size,
    stall: stall,
    wanted: wanted,
    progress: progress,
  );
  if (!wanted()) {
    if (await partial.exists()) await partial.delete();
    if (await metadata.exists()) await metadata.delete();
    return false;
  }
  if (have != copy.media.size) {
    throw PeerException('The copy from ${copy.deviceName} stopped early');
  }
  // A replacement between the server's precondition check and opening
  // the stream must not publish a partial assembled from different files.
  if (!paired()) {
    throw const PeerException('The source device is no longer paired');
  }
  final verified = await attempt.wait(
    client
        .open(
          route.address,
          route.fingerprint,
          '/v1/${buffered ? 'buffered' : 'media'}/${copy.media.id}',
          method: 'HEAD',
          cancellation: attempt,
          headers: {
            HttpHeaders.ifMatchHeader: '"$version"',
            if (buffered) 'x-sentorr-torrent': copy.media.release.infoHash,
          },
        )
        .timeout(stall),
  );
  final unchanged =
      verified.statusCode == HttpStatus.ok &&
      verified.headers.value(HttpHeaders.etagHeader) == '"$version"';
  await discardBody(verified);
  if (!unchanged) {
    await partial.delete();
    if (await metadata.exists()) await metadata.delete();
    throw const PeerException('The source file changed during copying');
  }
  return true;
}
