import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:logging/logging.dart';

import 'models.dart';
import 'range_transfer.dart';
import 'update_repository.dart';

final _log = Logger('sentorr.updates');

/// HTTP update artifacts use Sentorr's shared network owner. A verified
/// artifact survives restarts without redownloading.
class UpdateTransfer {
  const UpdateTransfer(this.dio, this.repository);
  final Dio dio;
  final UpdateRepository repository;

  Future<File> download(
    AppRelease release,
    UpdateArtifact artifact, {
    required CancelToken cancelToken,
    required void Function(int received, int total) onProgress,
    void Function()? onVerifying,
  }) async {
    final file = repository.artifactFile(artifact);
    if (await file.exists()) {
      try {
        await verifyArtifact(file, artifact);
        if (cancelToken.isCancelled) throw cancelToken.cancelError!;
        onProgress(artifact.sizeBytes, artifact.sizeBytes);
        return file;
      } on FormatException catch (error) {
        _log.info('Discarding an update file that fails verification: $error');
        await file.delete();
      }
    }
    final part = repository.partialArtifactFile(artifact);
    await file.parent.create(recursive: true);
    final transfer = RangeUpdateTransfer(
      dio: dio,
      artifact: artifact,
      target: part,
      cancelToken: cancelToken,
      onProgress: onProgress,
    );
    try {
      await transfer.download();
      onVerifying?.call();
      await verifyArtifact(part, artifact);
      if (cancelToken.isCancelled) throw cancelToken.cancelError!;
      final result = await part.rename(file.path);
      await transfer.clearParts();
      return result;
    } on FormatException {
      // The signed digest is the final authority, including retained bytes.
      await transfer.clearParts();
      rethrow;
    } finally {
      if (await part.exists()) await part.delete();
    }
  }
}

Future<void> verifyArtifact(File file, UpdateArtifact artifact) async {
  if (await file.length() != artifact.sizeBytes ||
      (await sha256.bind(file.openRead()).first).toString() !=
          artifact.sha256) {
    throw const FormatException('Update integrity verification failed');
  }
}
