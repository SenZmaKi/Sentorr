import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:logging/logging.dart';

import 'compatibility.dart';
import 'file_response.dart';
import 'file_version.dart';
import 'identity.dart';
import 'models.dart';

final _log = Logger('sentorr.sync.server');

/// The port a device listens on when it is free, so an address typed by
/// hand stays right across launches.
const preferredSyncPort = 47615;

/// Tells the other side which port this device listens on, since the
/// connection comes from another.
const syncPortHeader = 'x-sentorr-port';

/// A request the server refuses with [message] for the viewer, e.g. a
/// pairing attempt while pairing is closed.
class SyncRefusal implements Exception {
  const SyncRefusal(this.message, {this.status = HttpStatus.conflict});
  final String message;
  final int status;

  @override
  String toString() => message;
}

/// What the server answers with. Pairing comes from devices not yet
/// trusted; everything else only from a paired device's certificate.
abstract interface class SyncRoutes {
  Future<Map<String, dynamic>> pairStart(Map<String, dynamic> body);
  Future<Map<String, dynamic>> pairReveal(Map<String, dynamic> body);
  Future<Map<String, dynamic>> pairConfirm(
    Map<String, dynamic> body,
    DeviceAddress from,
  );

  /// The paired device with this certificate fingerprint, if any.
  PairedDevice? paired(String fingerprint);

  /// [device] reached this one from [address].
  void seen(PairedDevice device, DeviceAddress address);
  Future<Map<String, dynamic>> sync(
    PairedDevice device,
    Map<String, dynamic> body,
  );

  /// What this device shares: finished files and downloads under way.
  FutureOr<Map<String, dynamic>> library(PairedDevice device);
  SharedFile? media(PairedDevice device, String itemId);
}

/// Pairing steps bound to where the joiner called from, so another caller on
/// the network cannot answer for it. Routes without it get the plain steps.
abstract interface class BoundPairingRoutes {
  /// Whether [step] can be taken now; checked before reading its body.
  bool acceptsPairing(String step);
  Future<Map<String, dynamic>> pairStep(
    String step,
    Map<String, dynamic> body,
    DeviceAddress from,
  );
}

abstract interface class BufferedSyncRoutes {
  Future<void> buffered(
    HttpRequest request,
    PairedDevice device,
    String itemId,
  );
}

abstract interface class ContinuityRoutes {
  Future<Map<String, dynamic>> continuity(PairedDevice device);
  Future<Map<String, dynamic>> takePlayback(
    PairedDevice device,
    Map<String, dynamic> body,
  );
}

abstract interface class ContinuityCaptionRoutes {
  Future<Map<String, dynamic>> continuityCaption(
    PairedDevice device,
    Map<String, dynamic> body,
  );
}

/// HTTPS on every interface, presenting this device's certificate and
/// asking callers for theirs.
class SyncServer {
  SyncServer(
    this.identity,
    this.routes, {
    this.compatibility = PeerCompatibility.current,
  });
  final PeerCompatibility compatibility;
  final DeviceIdentity identity;
  final SyncRoutes routes;
  late final SecurityContext _context = identity.context();
  HttpServer? _server;

  int get port => _server?.port ?? 0;

  Future<void> start(Iterable<String> trusted) async {
    for (final pem in trusted) {
      try {
        trust(pem);
      } catch (error) {
        // One unreadable record must not take sync down for every device.
        _log.warning('Skipping a paired certificate that does not load', error);
      }
    }
    _server = await _bind(preferredSyncPort).catchError((Object error) {
      _log.info('Port $preferredSyncPort unavailable ($error); using any port');
      return _bind(0);
    });
    _log.info('Listening on port $port');
    _server!.listen((r) => unawaited(_handle(r)));
  }

  /// Lets [certificatePem]'s holder complete the TLS handshake. Whether it
  /// is still paired is checked on every request, so nothing is untrusted.
  void trust(String certificatePem) =>
      _context.setTrustedCertificatesBytes(utf8.encode(certificatePem));

  Future<HttpServer> _bind(int port) async {
    try {
      return await HttpServer.bindSecure(
        InternetAddress.anyIPv6,
        port,
        _context,
        requestClientCertificate: true,
      );
    } on SocketException catch (error) {
      _log.info('No IPv6 listener (${error.message}); listening on IPv4');
      return HttpServer.bindSecure(
        InternetAddress.anyIPv4,
        port,
        _context,
        requestClientCertificate: true,
      );
    }
  }

  Future<void> _handle(HttpRequest request) async {
    final path = request.uri.pathSegments;
    try {
      if (path.length == 3 && path[0] == 'v1' && path[1] == 'pair') {
        return await _pair(request, path[2]);
      }
      final certificate = request.certificate;
      final device = certificate == null
          ? null
          : routes.paired(fingerprintOfDer(certificate.der));
      if (device == null) {
        throw const SyncRefusal(
          'Not paired with this device',
          status: HttpStatus.forbidden,
        );
      }
      if (!compatibility.acceptsHeader(
        request.headers.value(compatibilityHeader),
      )) {
        throw const SyncRefusal(compatibilityMessage, status: 426);
      }
      request.response.headers.set(compatibilityHeader, compatibility.header);
      if (request.method == 'GET' && request.uri.path == '/v1/hello') {
        return await _json(request, compatibility.toJson());
      }
      routes.seen(device, _from(request));
      switch ((request.method, path)) {
        case ('GET', ['v1', 'continuity']):
          final handler = routes;
          if (handler is! ContinuityRoutes) {
            throw const SyncRefusal('Unavailable', status: 404);
          }
          await _json(
            request,
            await (handler as ContinuityRoutes).continuity(device),
          );
        case ('POST', ['v1', 'continuity', 'caption']):
          final handler = routes;
          if (handler is! ContinuityCaptionRoutes) {
            throw const SyncRefusal('Unavailable', status: 404);
          }
          await _json(
            request,
            await (handler as ContinuityCaptionRoutes).continuityCaption(
              device,
              await _body(request),
            ),
          );
        case ('POST', ['v1', 'continuity', 'take']):
          final handler = routes;
          if (handler is! ContinuityRoutes) {
            throw const SyncRefusal('Unavailable', status: 404);
          }
          await _json(
            request,
            await (handler as ContinuityRoutes).takePlayback(
              device,
              await _body(request),
            ),
          );
        case ('POST', ['v1', 'sync']):
          await _json(request, await routes.sync(device, await _body(request)));
        case ('GET', ['v1', 'library']):
          final library = await routes.library(device);
          if (routes.paired(device.fingerprint) == null) {
            throw const SyncRefusal(
              'Not paired with this device',
              status: HttpStatus.forbidden,
            );
          }
          if (library['revision'] != null &&
              request.headers.value('x-sentorr-library-revision') ==
                  library['revision']) {
            await _json(request, {
              'revision': library['revision'],
              'unchanged': true,
              'downloads': library['downloads'],
              if (library['streams'] != null) 'streams': library['streams'],
            });
          } else {
            await _json(request, library);
          }
        case ('GET' || 'HEAD', ['v1', 'buffered', final id]):
          final buffered = routes;
          if (buffered is! BufferedSyncRoutes) {
            throw const SyncRefusal('Gone', status: 404);
          }
          await (buffered as BufferedSyncRoutes).buffered(request, device, id);
        case ('GET' || 'HEAD', ['v1', 'media', final id]):
          final shared = routes.media(device, id);
          if (shared == null || !await shared.file.exists()) {
            throw const SyncRefusal('Gone', status: HttpStatus.notFound);
          }
          if (routes.paired(device.fingerprint) == null) {
            throw const SyncRefusal(
              'Not paired with this device',
              status: HttpStatus.forbidden,
            );
          }
          await sendFile(
            request,
            shared.file,
            version: shared.version,
            authorized: () => routes.paired(device.fingerprint) != null,
          );
        default:
          throw const SyncRefusal('Unknown', status: HttpStatus.notFound);
      }
    } on SyncRefusal catch (refusal) {
      _refused(request, refusal.status, refusal.message);
      await _error(request, refusal.status, refusal.message);
    } on FormatException catch (error) {
      _refused(request, HttpStatus.badRequest, error.message);
      await _error(request, HttpStatus.badRequest, error.message);
    } on TimeoutException {
      _refused(request, HttpStatus.requestTimeout, 'Body read timed out');
      await _error(request, HttpStatus.requestTimeout, 'Too slow');
    } catch (error, stack) {
      _log.warning(
        '${request.method} ${request.uri.path} failed',
        error,
        stack,
      );
      await _error(request, HttpStatus.internalServerError, 'Failed');
    }
  }

  void _refused(HttpRequest request, int status, String reason) {
    final from = request.connectionInfo?.remoteAddress.address ?? '?';
    _log.info(
      'Refused ${request.method} ${request.uri.path} from $from: '
      '$status $reason',
    );
  }

  static const _pairingSteps = {'start', 'reveal', 'confirm'};

  /// Pairing callers are not authenticated yet, so few at once.
  static const _maxPairing = 4;
  int _pairing = 0;

  Future<void> _pair(HttpRequest request, String step) async {
    if (request.method != 'POST') {
      throw const SyncRefusal('Use POST', status: HttpStatus.methodNotAllowed);
    }
    if (!_pairingSteps.contains(step)) {
      throw const SyncRefusal('Unknown', status: HttpStatus.notFound);
    }
    final bound = routes is BoundPairingRoutes
        ? routes as BoundPairingRoutes
        : null;
    if (bound != null && !bound.acceptsPairing(step)) {
      throw SyncRefusal(
        step == 'start' ? 'Not open for pairing' : 'Not pairing',
      );
    }
    if (_pairing >= _maxPairing) {
      throw const SyncRefusal('Busy', status: HttpStatus.serviceUnavailable);
    }
    _pairing++;
    final Map<String, dynamic> body;
    try {
      body = await _body(request, max: _maxPairingBody, slow: _pairingRead);
    } finally {
      _pairing--;
    }
    final from = _from(request);
    await _json(
      request,
      bound != null
          ? await bound.pairStep(step, body, from)
          : switch (step) {
              'start' => await routes.pairStart(body),
              'reveal' => await routes.pairReveal(body),
              _ => await routes.pairConfirm(body, from),
            },
    );
  }

  DeviceAddress _from(HttpRequest request) {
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
  static const _maxBody = 16 << 20;

  /// A pairing step carries an id, a name, a certificate and a nonce.
  static const _maxPairingBody = 64 << 10;

  /// Slow senders are cut off: no single chunk gap may exceed the first
  /// value, nor the whole body the second.
  static const _bodyRead = (
    idle: Duration(seconds: 30),
    total: Duration(minutes: 2),
  );
  static const _pairingRead = (
    idle: Duration(seconds: 10),
    total: Duration(seconds: 20),
  );

  Future<Map<String, dynamic>> _body(
    HttpRequest request, {
    int max = _maxBody,
    ({Duration idle, Duration total}) slow = _bodyRead,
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

  Future<void> _json(HttpRequest request, Object body) {
    request.response
      ..headers.contentType = ContentType.json
      ..write(jsonEncode(body));
    return request.response.close();
  }

  Future<void> _error(HttpRequest request, int status, String message) async {
    try {
      request.response.statusCode = status;
      await _json(request, {'error': message});
    } catch (_) {
      // The response had already started.
    }
  }

  Future<void> close() async => _server?.close(force: true);
}
