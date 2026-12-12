import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:logging/logging.dart';

import 'models.dart';
import 'update_repository.dart';

final _log = Logger('sentorr.updates');

/// Sentorr's queue owns torrent pieces; HTTP update artifacts use its network
/// owner instead. A verified artifact survives restarts without redownloading.
class UpdateTransfer {
  const UpdateTransfer(this.dio, this.repository);
  final Dio dio;
  final UpdateRepository repository;

  Future<File> download(
    AppRelease release,
    UpdateArtifact artifact, {
    required CancelToken cancelToken,
    required void Function(int received, int total) onProgress,
  }) async {
    final file = repository.artifactFile(artifact);
    if (await file.exists()) {
      try {
        await verifyArtifact(file, artifact);
        return file;
      } catch (error) {
        _log.info('Discarding an update file that fails verification: $error');
        await file.delete();
      }
    }
    final part = repository.partialArtifactFile(artifact);
    await file.parent.create(recursive: true);
    // Its own token, so an oversized body is not mistaken for the viewer
    // cancelling.
    final transfer = CancelToken();
    var oversized = false;
    unawaited(cancelToken.whenCancel.then((e) => transfer.cancel(e.message)));
    try {
      await dio.download(
        artifact.url.toString(),
        part.path,
        cancelToken: transfer,
        options: Options(headers: {'Cache-Control': 'no-cache'}),
        onReceiveProgress: (received, total) {
          if (received > artifact.sizeBytes && !oversized) {
            oversized = true;
            transfer.cancel('Update exceeds signed size');
          }
          onProgress(received, artifact.sizeBytes);
        },
      );
    } on DioException catch (error) {
      if (oversized && CancelToken.isCancel(error)) {
        throw FormatException(
          'Update exceeds its signed size of ${artifact.sizeBytes} bytes',
        );
      }
      rethrow;
    }
    try {
      await verifyArtifact(part, artifact);
    } catch (_) {
      if (await part.exists()) await part.delete();
      rethrow;
    }
    return part.rename(file.path);
  }
}

Future<void> verifyArtifact(File file, UpdateArtifact artifact) async {
  if (await file.length() != artifact.sizeBytes ||
      (await sha256.bind(file.openRead()).first).toString() !=
          artifact.sha256) {
    throw const FormatException('Update integrity verification failed');
  }
}
