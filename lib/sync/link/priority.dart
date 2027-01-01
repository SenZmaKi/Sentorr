import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:logging/logging.dart';

final _log = Logger('sentorr.sync.link');

/// DSCP CS5, which Wi-Fi sends ahead of ordinary traffic. Without it a pause
/// waits behind the video the same device is sending: up to two seconds on a
/// phone at 2.4 GHz, and long enough to seem gone.
const _first = 0xa0;

/// Has the network send what goes out on [socket] first. Best effort: where it
/// is refused, the link works as it did.
void sendFirst(Socket socket) {
  final apple = Platform.isMacOS || Platform.isIOS;
  final v6 = socket.address.type == InternetAddressType.IPv6;
  var set = false;
  Object? problem;
  void mark(int level, int option) {
    try {
      // The options want an int as the platform has it.
      final value = Uint8List(4)
        ..buffer.asByteData().setInt32(0, _first, Endian.host);
      socket.setRawOption(RawSocketOption(level, option, value));
      set = true;
    } on Object catch (error) {
      problem = error;
    }
  }

  // A v4 caller of a v6 socket is still sent v4 packets.
  mark(RawSocketOption.levelIPv4, apple || Platform.isWindows ? 3 : 1);
  if (v6) {
    mark(
      RawSocketOption.levelIPv6,
      apple ? 36 : (Platform.isWindows ? 39 : 67),
    );
  }
  if (!set) _log.info('The link has no priority on this network: $problem');
}

/// A server's sockets, which its requests do not give away.
class TrackedServerSocket extends Stream<Socket> implements ServerSocket {
  TrackedServerSocket(this._server);

  final SecureServerSocket _server;
  final _open = <(String, int), Socket>{};

  /// The one [request] came over.
  Socket? of(HttpRequest request) => switch (request.connectionInfo) {
    final info? => _open[(info.remoteAddress.address, info.remotePort)],
    null => null,
  };

  Socket _track(SecureSocket socket) {
    final from = (socket.remoteAddress.address, socket.remotePort);
    _open[from] = socket;
    void gone() {
      if (identical(_open[from], socket)) _open.remove(from);
    }

    socket.done.then((_) => gone(), onError: (Object _) => gone());
    return socket;
  }

  @override
  StreamSubscription<Socket> listen(
    void Function(Socket)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => _server
      .map(_track)
      .listen(
        onData,
        onError: onError,
        onDone: onDone,
        cancelOnError: cancelOnError,
      );

  @override
  InternetAddress get address => _server.address;
  @override
  int get port => _server.port;
  @override
  Future<ServerSocket> close() async {
    await _server.close();
    return this;
  }
}
