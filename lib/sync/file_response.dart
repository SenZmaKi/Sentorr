import 'dart:io';

import 'package:logging/logging.dart';

import 'served_files.dart';

final _log = Logger('sentorr.sync.files');

/// Sends [file] in answer to [request], honouring a single byte range so
/// the player on the other device can seek, while [authorized] holds.
Future<void> sendFile(
  HttpRequest request,
  File file, {
  required String Function(FileStat stat) version,
  bool Function()? authorized,
  ServedFiles? served,
}) => (served ?? ServedFiles.shared).during(
  file.path,
  () => _send(request, file, version: version, authorized: authorized),
);

Future<void> _send(
  HttpRequest request,
  File file, {
  required String Function(FileStat stat) version,
  bool Function()? authorized,
}) async {
  final response = request.response;
  final stat = await file.stat();
  if (authorized != null && !authorized()) {
    response.statusCode = HttpStatus.forbidden;
    return response.close();
  }
  final etag = '"${version(stat)}"';
  final expected = request.headers.value(HttpHeaders.ifMatchHeader);
  if (expected != null && expected != etag) {
    _log.info('Refused ${request.uri.path}: the file changed (HTTP 412)');
    response.statusCode = HttpStatus.preconditionFailed;
    return response.close();
  }
  response.headers.set(HttpHeaders.etagHeader, etag);
  final length = stat.size;
  response.headers
    ..set(HttpHeaders.acceptRangesHeader, 'bytes')
    ..set(HttpHeaders.cacheControlHeader, 'no-store')
    ..contentType = _typeOf(file.path);
  final range = request.method == 'GET'
      ? parseRange(request.headers.value(HttpHeaders.rangeHeader), length)
      : null;
  if (range == unsatisfiable) {
    _log.info('Refused ${request.uri.path}: range outside $length bytes');
    response
      ..statusCode = HttpStatus.requestedRangeNotSatisfiable
      ..headers.set(HttpHeaders.contentRangeHeader, 'bytes */$length')
      ..contentLength = 0;
    return response.close();
  }
  final start = range?.start ?? 0, end = range?.end ?? length - 1;
  response.contentLength = length == 0 ? 0 : end - start + 1;
  if (range != null) {
    response
      ..statusCode = HttpStatus.partialContent
      ..headers.set(
        HttpHeaders.contentRangeHeader,
        'bytes $start-$end/$length',
      );
  }
  if (request.method == 'GET' && length > 0) {
    // Unpairing mid-stream drops the connection short of its length.
    await response.addStream(
      file.openRead(start, end + 1).map((chunk) {
        if (authorized == null || authorized()) return chunk;
        throw const HttpException('Device unpaired mid-stream');
      }),
    );
  }
  await response.close();
}

/// A range no byte of the file satisfies.
const unsatisfiable = (start: -1, end: -1);

/// The inclusive bytes `bytes=a-b`, `a-` or `-n` asks for; null for the
/// whole file, including headers this does not understand.
({int start, int end})? parseRange(String? header, int length) {
  final match = RegExp(r'^bytes=(\d*)-(\d*)$').firstMatch(header?.trim() ?? '');
  if (match == null) return null;
  final first = int.tryParse(match[1]!), last = int.tryParse(match[2]!);
  if (first == null && last == null) return null;
  // Too large to read is not the same as left out.
  if ((first == null && match[1]!.isNotEmpty) ||
      (last == null && match[2]!.isNotEmpty)) {
    return null;
  }
  if (first == null) {
    if (last == 0 || length == 0) return unsatisfiable;
    return (start: length - last!.clamp(0, length), end: length - 1);
  }
  if (first >= length || (last != null && last < first)) return unsatisfiable;
  return (
    start: first,
    end: last == null ? length - 1 : last.clamp(0, length - 1),
  );
}

ContentType _typeOf(String path) =>
    switch (path.toLowerCase().split('.').last) {
      'mp4' || 'm4v' => ContentType('video', 'mp4'),
      'mkv' => ContentType('video', 'x-matroska'),
      'webm' => ContentType('video', 'webm'),
      'mov' => ContentType('video', 'quicktime'),
      'avi' => ContentType('video', 'x-msvideo'),
      'ts' => ContentType('video', 'mp2t'),
      _ => ContentType.binary,
    };
