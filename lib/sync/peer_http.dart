import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:logging/logging.dart';

import 'models.dart';
import 'peer_request.dart';

final _log = Logger('sentorr.sync.client');

const _timedKey = #sentorr_TimedRequests;

/// Runs [body] with [sent] collecting the requests it sends.
R withTimedRequests<R>(TimedRequests sent, R Function() body) =>
    runZoned(body, zoneValues: {_timedKey: sent});

/// The requests one timed operation sent, aborted together when it gives up.
class TimedRequests {
  final _requests = <HttpClientRequest>[];
  bool aborted = false;

  void add(HttpClientRequest request) {
    _requests.add(request);
    if (aborted) request.abort(TimeoutException('Peer request timed out'));
  }

  void abort() {
    aborted = true;
    for (final request in _requests) {
      request.abort(TimeoutException('Peer request timed out'));
    }
  }
}

/// Sends one request to [to], explaining connection failures.
Future<HttpClientResponse> sendPeerRequest(
  HttpClient client,
  DeviceAddress to,
  String path,
  Map<String, dynamic>? body,
  String method,
  Map<String, String> headers, [
  TimedRequests? sent,
]) async {
  final uri = Uri(scheme: 'https', host: to.host, port: to.port, path: path);
  try {
    final request = await client.openUrl(method, uri);
    sent ??= Zone.current[_timedKey] as TimedRequests?;
    sent?.add(request);
    if (sent?.aborted ?? false) {
      throw TimeoutException('Peer request timed out');
    }
    headers.forEach(request.headers.set);
    if (body != null) {
      request.headers.contentType = ContentType.json;
      request.write(jsonEncode(body));
    }
    return await request.close();
  } on SocketException catch (error) {
    _log.info('Could not reach ${to.host}:${to.port}: ${error.message}');
    throw const PeerException(
      "Couldn't reach it. Check that Sentorr is open there, on the same "
      'network.',
    );
  } on HttpException {
    // A server drops a certificate it does not trust mid-handshake.
    throw const PeerException(
      'The device closed the connection; it may no longer be paired',
    );
  } on HandshakeException {
    throw const PeerException(
      "The device's identity did not match, or it no longer trusts this one",
    );
  }
}

/// Peer state is small; a reply this large is not one.
const _maxResponse = 32 << 20;

/// [response]'s JSON object, or its error as a [PeerException].
Future<Map<String, dynamic>> decodePeerJson(
  HttpClientResponse response, {
  int limit = _maxResponse,
}) async {
  final bytes = BytesBuilder(copy: false);
  await for (final chunk in response) {
    bytes.add(chunk);
    if (bytes.length > limit) {
      throw PeerException(
        'The device sent more than ${limit >> 10} KiB',
        status: response.statusCode,
      );
    }
  }
  final text = utf8.decode(bytes.takeBytes());
  final json = text.isEmpty ? null : jsonDecode(text);
  if (response.statusCode >= 400) {
    throw PeerException(
      json is Map && json['error'] is String
          ? json['error'] as String
          : 'The device answered ${response.statusCode}',
      status: response.statusCode,
    );
  }
  if (json is! Map<String, dynamic>) {
    throw const PeerException('The device sent something unexpected');
  }
  return json;
}
