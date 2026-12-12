import 'dart:async';
import 'dart:io';

import 'compatibility.dart';
import 'identity.dart';
import 'models.dart';
import 'peer_http.dart';
import 'peer_request.dart';
import 'server.dart';

export 'peer_request.dart';

/// Talks to other devices' [SyncServer]s. Paired devices are pinned to
/// their certificate and see this device's; pairing trusts nothing yet and
/// reports which certificate the host presented.
class PeerClient {
  PeerClient(
    this.identity, {
    required this.port,
    this.compatibility = PeerCompatibility.current,
  });
  final PeerCompatibility compatibility;
  final DeviceIdentity identity;

  /// Where this device listens, sent so the other can call back.
  final int Function() port;

  final _pinned = <String, HttpClient>{};
  final _idleMedia = <String, List<HttpClient>>{};
  final _activeMedia = <String, Set<HttpClient>>{};
  final _epochs = <String, int>{};
  bool _closed = false;
  HttpClient? _pairing;
  String? _presented;

  /// [path]'s JSON from the device holding [fingerprint] at [to].
  Future<Map<String, dynamic>> call(
    DeviceAddress to,
    String fingerprint,
    String path, {
    Map<String, dynamic>? body,
    Map<String, String> headers = const {},
    Duration timeout = const Duration(seconds: 20),
  }) async {
    final sent = TimedRequests();
    try {
      // Carried by the zone, so [open] keeps its signature for subclasses.
      final response = await withTimedRequests(
        sent,
        () => open(to, fingerprint, path, body: body, headers: headers),
      ).timeout(timeout);
      return await decodePeerJson(response).timeout(timeout);
    } on TimeoutException {
      // Stop the request itself, so a late write cannot still land.
      _abort(sent);
      rethrow;
    }
  }

  static void _abort(TimedRequests sent) => sent.abort();

  /// The raw response, for media; [headers] are sent as given.
  Future<HttpClientResponse> open(
    DeviceAddress to,
    String fingerprint,
    String path, {
    Map<String, dynamic>? body,
    String method = 'GET',
    Map<String, String> headers = const {},
    PeerRequest? cancellation,
  }) async {
    HttpClient create() => HttpClient(context: identity.context())
      ..connectionTimeout = const Duration(seconds: 5)
      ..badCertificateCallback = (certificate, _, _) =>
          fingerprintOfDer(certificate.der) == fingerprint;
    if (_closed) throw const PeerException('Peer client closed');
    final idle = _idleMedia.putIfAbsent(fingerprint, () => []);
    final client = cancellation == null
        ? (_pinned[fingerprint] ??= create())
        : (idle.isEmpty ? create() : idle.removeLast());
    if (cancellation != null) {
      final epoch = _epochs[fingerprint] ?? 0;
      final active = _activeMedia.putIfAbsent(fingerprint, () => {});
      active.add(client);
      cancellation.bind(
        client,
        release: (reusable) {
          active.remove(client);
          if (reusable &&
              !_closed &&
              (_epochs[fingerprint] ?? 0) == epoch &&
              idle.length < 4) {
            idle.add(client);
          } else {
            client.close(force: true);
          }
        },
      );
    }
    if (cancellation?.isCancelled == true) {
      throw const PeerException('Request cancelled');
    }
    final metadata = {
      ...headers,
      syncPortHeader: '${port()}',
      compatibilityHeader: compatibility.header,
    };
    // Probe every operation: a peer may have restarted into another build.
    // In particular, never POST user state to a legacy server before probing.
    final hello = await sendPeerRequest(
      client,
      to,
      '/v1/hello',
      null,
      'GET',
      metadata,
    ).timeout(const Duration(seconds: 10));
    if (hello.statusCode == HttpStatus.notFound) {
      await hello.drain<void>();
      throw const PeerException(compatibilityMessage, status: 426);
    }
    final declaration = await decodePeerJson(
      hello,
      limit: 64 << 10,
    ).timeout(const Duration(seconds: 10));
    if (!compatibility.accepts(declaration)) {
      throw const PeerException(compatibilityMessage, status: 426);
    }
    final response = await sendPeerRequest(
      client,
      to,
      path,
      body,
      body == null ? method : 'POST',
      metadata,
    );
    // Recheck the response too, before decoding state or forwarding file bytes.
    if (response.statusCode < 400 &&
        !compatibility.acceptsHeader(
          response.headers.value(compatibilityHeader),
        )) {
      await response.drain<void>();
      throw const PeerException(compatibilityMessage, status: 426);
    }
    return response;
  }

  /// A pairing step at [to], answered with which certificate it presented.
  Future<({Map<String, dynamic> body, String fingerprint})> pair(
    DeviceAddress to,
    String step,
    Map<String, dynamic> body, {
    Duration timeout = const Duration(seconds: 20),
  }) async {
    // No certificate of ours: the host does not trust it yet.
    final client = _pairing ??=
        HttpClient(context: SecurityContext(withTrustedRoots: false))
          ..connectionTimeout = const Duration(seconds: 5)
          ..badCertificateCallback = (certificate, _, _) {
            _presented = fingerprintOfDer(certificate.der);
            return true;
          };
    final sent = TimedRequests();
    final HttpClientResponse response;
    final Map<String, dynamic> json;
    final String? presented;
    try {
      response = await sendPeerRequest(
        client,
        to,
        '/v1/pair/$step',
        body,
        'POST',
        {syncPortHeader: '${port()}'},
        sent,
      ).timeout(timeout);
      presented = response.certificate == null
          ? _presented
          : fingerprintOfDer(response.certificate!.der);
      json = await decodePeerJson(response, limit: 64 << 10).timeout(timeout);
    } on TimeoutException {
      _abort(sent);
      rethrow;
    }
    if (presented == null) throw const PeerException('No certificate');
    return (body: json, fingerprint: presented);
  }

  /// Forgets [fingerprint]'s connections, e.g. once unpaired.
  void forget(String fingerprint) {
    _epochs[fingerprint] = (_epochs[fingerprint] ?? 0) + 1;
    _pinned.remove(fingerprint)?.close(force: true);
    for (final client in [
      ...?_idleMedia.remove(fingerprint),
      ...?_activeMedia.remove(fingerprint),
    ]) {
      client.close(force: true);
    }
  }

  void close() {
    _closed = true;
    for (final fingerprint in {..._idleMedia.keys, ..._activeMedia.keys}) {
      forget(fingerprint);
    }
    for (final client in _pinned.values) {
      client.close(force: true);
    }
    _pinned.clear();
    _pairing?.close(force: true);
  }
}
