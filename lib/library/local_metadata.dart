import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';
import 'package:path/path.dart' as p;

import '../downloads/manager.dart';
import '../torrents/metadata_identity.dart';
import 'models.dart';

final _log = Logger('sentorr.library.metadata');

/// [entry]'s torrent metadata already on this device, so it can be checked
/// and recovered offline: its download's own, or the info dictionary its
/// resume state keeps beside the file. Null when neither is there.
Future<Uint8List?> localMetadata(Ref ref, LibraryEntry entry) async {
  final queued = ref
      .read(downloadsProvider)
      .value
      ?.where((d) => d.id == entry.downloadId)
      .firstOrNull
      ?.job
      .torrentData;
  if (queued != null) {
    try {
      validateMetadataIdentity(queued, entry.infoHash);
      return queued;
    } on FormatException catch (error) {
      // A record from another torrent; the resume state may still match.
      _log.info(
        'Download ${entry.downloadId} metadata is not ${entry.infoHash}',
        error,
      );
    }
  }
  final resume = resumeFileOf(entry);
  if (resume == null) {
    _log.info('No resume state for invalid info hash ${entry.infoHash}');
    return null;
  }
  try {
    if (!await resume.exists()) return null;
    final data = metadataFromResume(await resume.readAsBytes(), entry.infoHash);
    if (data == null) {
      _log.info('${resume.path} has no metadata for ${entry.infoHash}');
    }
    return data;
  } on FileSystemException catch (error) {
    _log.info('Could not read ${resume.path}', error);
    return null;
  }
}

/// A v1, v2 or base32 info hash: anything else, e.g. from a paired device,
/// must not become part of a file name.
final _hash = RegExp(r'^(?:[0-9a-fA-F]{40}|[0-9a-fA-F]{64}|[A-Za-z2-7]{32})$');

/// Where the torrent engine keeps [entry]'s torrent's resume state; null
/// when its info hash is not one, so it cannot name a path.
File? resumeFileOf(LibraryEntry entry) => _hash.hasMatch(entry.infoHash)
    ? File(p.join(entry.saveDirectory, '.${entry.infoHash}.resume'))
    : null;
