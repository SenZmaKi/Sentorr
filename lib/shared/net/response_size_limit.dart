import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';

/// Request extra: the most body bytes a caller accepts, after decoding.
/// Larger responses fail with a [ResponseTooLarge] cause instead of being
/// buffered whole, so an untrusted server cannot exhaust memory.
const maxResponseBytesKey = 'sentorr.maxResponseBytes';

class ResponseTooLarge implements Exception {
  const ResponseTooLarge(this.limit);
  final int limit;

  @override
  String toString() => 'Response body exceeded $limit bytes';
}

/// Enforces [maxResponseBytesKey] for whichever transport it wraps.
class ResponseSizeLimitAdapter implements HttpClientAdapter {
  ResponseSizeLimitAdapter(this.inner);
  final HttpClientAdapter inner;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final body = await inner.fetch(options, requestStream, cancelFuture);
    final limit = options.extra[maxResponseBytesKey];
    if (limit is! int) return body;
    final declared = int.tryParse(
      body.headers[Headers.contentLengthHeader]?.firstOrNull ?? '',
    );
    if (declared != null && declared > limit) {
      // Cancelling the unread body releases its connection.
      await body.stream.listen(null).cancel();
      throw DioException(
        requestOptions: options,
        error: ResponseTooLarge(limit),
        message: 'Response body exceeded $limit bytes',
      );
    }
    body.stream = _capped(body.stream, limit);
    return body;
  }

  static Stream<Uint8List> _capped(Stream<Uint8List> source, int limit) async* {
    var received = 0;
    await for (final chunk in source) {
      received += chunk.length;
      // Leaving the loop cancels the source, releasing the connection.
      if (received > limit) {
        throw ResponseTooLarge(limit);
      }
      yield chunk;
    }
  }

  @override
  void close({bool force = false}) => inner.close(force: force);
}
