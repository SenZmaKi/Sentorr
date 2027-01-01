import 'dart:async';
import 'dart:io';

import '../identity.dart';
import '../models.dart';
import '../server_io.dart';
import 'priority.dart';
import 'socket_link.dart';

const linkPath = '/v2/link';

/// One attempt to connect to a paired device at [to], pinned to its
/// certificate and presenting this device's.
class LinkDial {
  LinkDial(
    this.to, {
    required DeviceIdentity identity,
    required String fingerprint,
    required this._port,
  }) {
    final context = identity.context();
    _client
      ..connectionTimeout = _limit
      ..connectionFactory = (uri, _, _) async {
        final task = await SecureSocket.startConnect(
          uri.host,
          uri.port,
          context: context,
          onBadCertificate: (certificate) =>
              fingerprintOfDer(certificate.der) == fingerprint,
        );
        _connecting = task;
        return ConnectionTask.fromSocket(
          task.socket.then((socket) {
            sendFirst(socket);
            return socket;
          }),
          task.cancel,
        );
      };
  }

  static const _limit = Duration(seconds: 5);

  final DeviceAddress to;

  /// Where this device listens, so the other can dial back.
  final int _port;
  final _client = HttpClient();
  ConnectionTask<SecureSocket>? _connecting;
  WebSocket? _socket;
  bool _aborted = false;

  Future<WebSocket> connect() async {
    final connecting = WebSocket.connect(
      '${Uri(scheme: 'wss', host: to.host, port: to.port, path: linkPath)}',
      headers: {syncPortHeader: '$_port'},
      compression: CompressionOptions.compressionOff,
      maxPayloadLength: maxLinkMessage,
      customClient: _client,
    );
    try {
      final socket = await connecting.timeout(_limit);
      if (_aborted) {
        socket.close().ignore();
        throw const LinkRefused('Dialling was abandoned');
      }
      return _socket = socket;
    } on TimeoutException {
      _connecting?.cancel();
      connecting.then((late) => late.close()).ignore();
      rethrow;
    } finally {
      // An upgraded socket is no longer the client's.
      _client.close(force: true);
    }
  }

  void abort() {
    _aborted = true;
    _connecting?.cancel();
    _client.close(force: true);
    _socket?.close().ignore();
  }
}

/// Why dialling failed, for the log.
String dialProblem(Object error) => switch (error) {
  TimeoutException() => 'no answer in time',
  SocketException(:final message, :final osError) =>
    osError?.message ?? message,
  HandshakeException() => 'its identity did not match, or it refused this one',
  WebSocketException(httpStatusCode: HttpStatus.forbidden) =>
    'not paired there',
  WebSocketException(httpStatusCode: final int status) =>
    'it answered HTTP $status',
  _ => '$error',
};
