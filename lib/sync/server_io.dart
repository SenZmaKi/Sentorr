import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'models.dart';
import 'server_routes.dart';

/// The port a device listens on when it is free, so an address typed by
/// hand stays right across launches.
const preferredSyncPort = 47615;

/// Tells the other side which port this device listens on, since the
/// connection comes from another.
const syncPortHeader = 'x-sentorr-port';

/// Where [request] came from, with the port its device listens on.
DeviceAddress requestOrigin(HttpRequest request) {
  final remote = request.connectionInfo!.remoteAddress;
  // A v4 caller of a dual-stack socket arrives as ::ffff:a.b.c.d.
  final host = remote.address.startsWith('::ffff:')
      ? remote.address.substring(7)
      : remote.address;
  final port = int.tryParse(request.headers.value(syncPortHeader) ?? '');
  final valid = port != null && port > 0 && port <= 65535;
  return (host: host, port: valid ? port : preferredSyncPort);
}

/// Sync state is small; anything this large is not one.
const maxSyncBody = 16 << 20;

/// A pairing step carries an id, a name, a certificate and a nonce.
const maxPairingBody = 64 << 10;

/// Slow senders are cut off: no single chunk gap may exceed the first
/// value, nor the whole body the second.
typedef BodyPace = ({Duration idle, Duration total});
const syncBodyPace = (idle: Duration(seconds: 30), total: Duration(minutes: 2));
const pairingBodyPace = (
  idle: Duration(seconds: 10),
  total: Duration(seconds: 20),
);

/// [request]'s JSON object body, refused when too large, slow or not one.
Future<Map<String, dynamic>> readJsonBody(
  HttpRequest request, {
  int max = maxSyncBody,
  BodyPace slow = syncBodyPace,
}) async {
  final bytes = BytesBuilder(copy: false);
  final clock = Stopwatch()..start();
  await for (final chunk in request.timeout(slow.idle)) {
    bytes.add(chunk);
    if (bytes.length > max) {
      throw const SyncRefusal('Too large', status: HttpStatus.badRequest);
    }
    if (clock.elapsed > slow.total) throw TimeoutException('Body read');
  }
  final json = jsonDecode(utf8.decode(bytes.takeBytes()));
  if (json is! Map<String, dynamic>) {
    throw const SyncRefusal('Expected an object', status: 400);
  }
  return json;
}

Future<void> sendJson(HttpRequest request, Object body) {
  request.response
    ..headers.contentType = ContentType.json
    ..write(jsonEncode(body));
  return request.response.close();
}

Future<void> sendJsonError(
  HttpRequest request,
  int status,
  String message,
) async {
  try {
    request.response.statusCode = status;
    await sendJson(request, {'error': message});
  } catch (_) {
    // The response had already started.
  }
}
