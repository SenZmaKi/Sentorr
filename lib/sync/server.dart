import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:logging/logging.dart';

import 'compatibility.dart';
import 'file_response.dart';
import 'identity.dart';
import 'link/dial.dart' show linkPath;
import 'server_io.dart';
import 'server_routes.dart';

export 'server_io.dart' show preferredSyncPort, syncPortHeader;
export 'server_routes.dart';

final _log = Logger('sentorr.sync.server');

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
      // Its hello compares versions, so the formats below do not matter.
      if (request.uri.path == linkPath && routes is LinkRoutes) {
        routes.seen(device, requestOrigin(request));
        return await (routes as LinkRoutes).link(request, device);
      }
      if (!compatibility.acceptsHeader(
        request.headers.value(compatibilityHeader),
      )) {
        throw const SyncRefusal(compatibilityMessage, status: 426);
      }
      request.response.headers.set(compatibilityHeader, compatibility.header);
      if (request.method == 'GET' && request.uri.path == '/v1/hello') {
        return await sendJson(request, compatibility.toJson());
      }
      if (request.method == 'POST' && request.uri.path == '/v1/unpair') {
        final handler = routes;
        if (handler is! UnpairRoutes) {
          throw const SyncRefusal('Unknown', status: HttpStatus.notFound);
        }
        await (handler as UnpairRoutes).unpairedBy(device);
        return await sendJson(request, const {});
      }
      routes.seen(device, requestOrigin(request));
      switch ((request.method, path)) {
        case ('GET', ['v1', 'continuity']):
          final handler = routes;
          if (handler is! ContinuityRoutes) {
            throw const SyncRefusal('Unavailable', status: 404);
          }
          await sendJson(
            request,
            await (handler as ContinuityRoutes).continuity(device),
          );
        case ('POST', ['v1', 'continuity', 'caption']):
          final handler = routes;
          if (handler is! ContinuityCaptionRoutes) {
            throw const SyncRefusal('Unavailable', status: 404);
          }
          await sendJson(
            request,
            await (handler as ContinuityCaptionRoutes).continuityCaption(
              device,
              await readJsonBody(request),
            ),
          );
        case ('POST', ['v1', 'continuity', 'take']):
          final handler = routes;
          if (handler is! ContinuityRoutes) {
            throw const SyncRefusal('Unavailable', status: 404);
          }
          await sendJson(
            request,
            await (handler as ContinuityRoutes).takePlayback(
              device,
              await readJsonBody(request),
            ),
          );
        case ('POST', ['v1', 'sync']):
          await sendJson(
            request,
            await routes.sync(device, await readJsonBody(request)),
          );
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
            await sendJson(request, {
              'revision': library['revision'],
              'unchanged': true,
              'downloads': library['downloads'],
              if (library['streams'] != null) 'streams': library['streams'],
            });
          } else {
            await sendJson(request, library);
          }
        case ('GET' || 'HEAD', ['v1', 'buffered', final id]):
          final buffered = routes;
          if (buffered is! BufferedSyncRoutes) {
            throw const SyncRefusal('Gone', status: 404);
          }
          await (buffered as BufferedSyncRoutes).buffered(request, device, id);
        case ('GET', ['v1', 'subtitles', final id]):
          final handler = routes;
          final found = handler is SubtitleRoutes
              ? await (handler as SubtitleRoutes).subtitles(device, id)
              : null;
          if (found == null) {
            throw const SyncRefusal('Gone', status: HttpStatus.notFound);
          }
          if (routes.paired(device.fingerprint) == null) {
            throw const SyncRefusal(
              'Not paired with this device',
              status: HttpStatus.forbidden,
            );
          }
          await sendJson(request, found);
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
      await sendJsonError(request, refusal.status, refusal.message);
    } on FormatException catch (error) {
      _refused(request, HttpStatus.badRequest, error.message);
      await sendJsonError(request, HttpStatus.badRequest, error.message);
    } on TimeoutException {
      _refused(request, HttpStatus.requestTimeout, 'Body read timed out');
      await sendJsonError(request, HttpStatus.requestTimeout, 'Too slow');
    } catch (error, stack) {
      _log.warning(
        '${request.method} ${request.uri.path} failed',
        error,
        stack,
      );
      await sendJsonError(request, HttpStatus.internalServerError, 'Failed');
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
      body = await readJsonBody(
        request,
        max: maxPairingBody,
        slow: pairingBodyPace,
      );
    } finally {
      _pairing--;
    }
    final from = requestOrigin(request);
    await sendJson(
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

  Future<void> close() async => _server?.close(force: true);
}
