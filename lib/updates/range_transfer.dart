import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:http2/transport.dart';
import 'package:logging/logging.dart';

import 'models.dart';

final _log = Logger('sentorr.updates');

/// Downloads independently resumable byte ranges. Each part's length is its
/// checkpoint, and its directory identifies the signed artifact digest.
class RangeUpdateTransfer {
  RangeUpdateTransfer({
    required this.dio,
    required this.artifact,
    required this.target,
    required CancelToken cancelToken,
    required this.onProgress,
  }) : parts = Directory('${target.path}.${artifact.sha256}.parts') {
    if (cancelToken.isCancelled) {
      _cancel.cancel(cancelToken.cancelError);
    } else {
      unawaited(cancelToken.whenCancel.then(_cancel.cancel));
    }
  }

  final Dio dio;
  final UpdateArtifact artifact;
  final File target;
  final Directory parts;
  final void Function(int, int) onProgress;
  final _cancel = CancelToken();
  final _progressClock = Stopwatch()..start();
  int _received = 0;
  int _lastProgressMs = -100;

  int get _size => artifact.sizeBytes;
  int get _partCount => _size < 16 * 1024 * 1024
      ? 1
      : _size < 64 * 1024 * 1024
      ? 2
      : 4;

  Future<void> download() async {
    // Probe the same representation the workers will request. Servers that
    // ignore Range can still supply the entire file in the probe response.
    final probeEnd = min(1, _size - 1);
    final probe = await _retry(() => _request(0, probeEnd));
    if (probe.statusCode == 200) {
      _log.info('Update host does not support ranges; using a single request');
      await _downloadWhole(probe);
      return;
    }
    await _validateRange(probe, 0, probeEnd);
    await probe.data!.stream.listen(null).cancel();
    await parts.create(recursive: true);

    final ranges = <({File file, int start, int end})>[
      for (var i = 0; i < _partCount; i++)
        (
          file: File('${parts.path}${Platform.pathSeparator}$i'),
          start: _size * i ~/ _partCount,
          end: _size * (i + 1) ~/ _partCount - 1,
        ),
    ];
    for (final range in ranges) {
      final length = await _length(range.file);
      if (length > range.end - range.start + 1) {
        await range.file.delete();
      } else {
        _received += length;
      }
    }
    _publish(force: true);
    if (_received > 0) {
      _log.info('Resuming update with $_received of $_size bytes retained');
    }
    Object? failure;
    StackTrace? failureStack;
    await Future.wait([
      for (final range in ranges)
        _retry(() => _downloadRange(range.file, range.start, range.end))
            .catchError((Object error, StackTrace stack) {
              if (failure == null) {
                failure = error;
                failureStack = stack;
                _cancel.cancel('Update range failed');
              }
            }),
    ]);
    if (failure != null) Error.throwWithStackTrace(failure!, failureStack!);
    _checkCancelled();
    final output = target.openWrite();
    try {
      for (final range in ranges) {
        _checkCancelled();
        await output.addStream(range.file.openRead());
      }
      await output.flush();
    } finally {
      await output.close();
    }
  }

  Future<void> _downloadWhole(Response<ResponseBody> probe) async {
    Response<ResponseBody>? initial = probe;
    try {
      await _retry(() async {
        _received = 0;
        _publish(force: true);
        final response = initial ?? await _request();
        initial = null;
        if (response.statusCode != 200) {
          await _reject(response, 'Expected full update response');
        }
        await _write(response, target, _size, append: false);
      });
    } finally {
      await initial?.data?.stream.listen(null).cancel();
    }
  }

  Future<void> _downloadRange(File file, int start, int end) async {
    final offset = start + await _length(file);
    if (offset > end) return;
    final response = await _request(offset, end);
    await _validateRange(response, offset, end);
    await _write(response, file, end - offset + 1, append: true);
  }

  Future<Response<ResponseBody>> _request([int? start, int? end]) async {
    _checkCancelled();
    try {
      return await dio.get<ResponseBody>(
        artifact.url.toString(),
        cancelToken: _cancel,
        options: Options(
          responseType: ResponseType.stream,
          receiveTimeout: const Duration(seconds: 30),
          headers: {
            'Cache-Control': 'no-cache',
            'Accept-Encoding': 'identity',
            'Accept': 'application/octet-stream',
            if (start != null) 'Range': 'bytes=$start-$end',
          },
        ),
      );
    } on DioException catch (error) {
      final body = error.response?.data;
      if (body is ResponseBody) await body.stream.listen(null).cancel();
      rethrow;
    }
  }

  Future<void> _validateRange(
    Response<ResponseBody> response,
    int start,
    int end,
  ) async {
    if (response.statusCode != 206 ||
        response.headers.value('content-range') != 'bytes $start-$end/$_size') {
      await _reject(response, 'Invalid update range $start-$end');
    }
  }

  Future<Never> _reject(Response<ResponseBody> response, String reason) async {
    await response.data!.stream.listen(null).cancel();
    throw FormatException(reason);
  }

  Future<void> _write(
    Response<ResponseBody> response,
    File file,
    int expected, {
    required bool append,
  }) async {
    final encoding = response.headers.value('content-encoding');
    if (encoding != null && encoding != 'identity') {
      await _reject(response, 'Unexpected update content encoding');
    }
    final declared = int.tryParse(
      response.headers.value(Headers.contentLengthHeader) ?? '',
    );
    if (declared != null && declared != expected) {
      await _reject(response, 'Unexpected update content length');
    }
    final RandomAccessFile writer;
    try {
      writer = await file.open(mode: append ? FileMode.append : FileMode.write);
    } catch (_) {
      await response.data!.stream.listen(null).cancel();
      rethrow;
    }
    var written = 0;
    try {
      await for (final chunk in response.data!.stream) {
        _checkCancelled();
        if (written + chunk.length > expected) {
          throw const FormatException('Update exceeds its signed size');
        }
        await writer.writeFrom(chunk);
        written += chunk.length;
        _received += chunk.length;
        _publish();
      }
    } finally {
      await writer.close();
    }
    if (written != expected) {
      throw const HttpException('Update response ended prematurely');
    }
  }

  Future<T> _retry<T>(Future<T> Function() action) async {
    for (var attempt = 1; ; attempt++) {
      _checkCancelled();
      try {
        return await action();
      } catch (error) {
        _checkCancelled();
        if (attempt >= 3 || !_retryable(error)) rethrow;
        _log.info('Update request failed, retrying ($attempt/2)', error);
        await Future.any<void>([
          Future.delayed(Duration(seconds: attempt)),
          _cancel.whenCancel.then<void>((error) => throw error),
        ]);
      }
    }
  }

  static bool _retryable(Object error) {
    if (error is DioException) {
      final status = error.response?.statusCode;
      if (status != null) {
        return status == 408 || status >= 500;
      }
      return switch (error.type) {
        DioExceptionType.connectionTimeout ||
        DioExceptionType.receiveTimeout ||
        DioExceptionType.sendTimeout ||
        DioExceptionType.connectionError => true,
        DioExceptionType.unknown => _retryable(
          error.error ?? error.message ?? '',
        ),
        _ => false,
      };
    }
    return error is SocketException ||
        error is HttpException ||
        error is TimeoutException ||
        error is TransportException;
  }

  Future<int> _length(File file) async =>
      await file.exists() ? file.length() : 0;

  void _checkCancelled() {
    if (_cancel.isCancelled) throw _cancel.cancelError!;
  }

  void _publish({bool force = false}) {
    final now = _progressClock.elapsedMilliseconds;
    if (!force && _received != _size && now - _lastProgressMs < 100) return;
    _lastProgressMs = now;
    onProgress(_received, _size);
  }

  Future<void> clearParts() async {
    if (await parts.exists()) await parts.delete(recursive: true);
  }
}
