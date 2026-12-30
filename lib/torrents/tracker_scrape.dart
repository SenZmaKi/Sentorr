import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

/// Hashes one UDP scrape can carry without exceeding a packet (BEP 15).
const maxScrapeHashes = 70;

/// Asks a UDP [tracker] how many seeders each of [hashes] has. Scraping only
/// reads counts: it never joins a swarm. Throws when the tracker refuses or
/// has not answered everything within [timeout].
Future<Map<String, int>> scrapeSeeders(
  Uri tracker,
  List<String> hashes, {
  Duration timeout = const Duration(milliseconds: 1500),
}) async {
  RawDatagramSocket? socket;
  var expired = false;
  try {
    return await () async {
      final address = (await InternetAddress.lookup(
        tracker.host,
        type: InternetAddressType.IPv4,
      )).first;
      final bound = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      socket = bound;
      if (expired) {
        bound.close();
        throw TimeoutException('Tracker lookup outlived its deadline');
      }
      final exchange = _Exchange(bound, address, tracker.port);
      final connection = await exchange.ask(
        action: 0,
        header: _connectHeader,
        minimum: 8,
      );
      final id = Uint8List.sublistView(connection, 0, 8);
      final seeders = <String, int>{};
      for (var at = 0; at < hashes.length; at += maxScrapeHashes) {
        final batch = hashes.sublist(
          at,
          min(at + maxScrapeHashes, hashes.length),
        );
        final counts = await exchange.ask(
          action: 2,
          header: id,
          body: [for (final hash in batch) ..._bytes(hash)],
          minimum: 12 * batch.length,
        );
        final view = ByteData.sublistView(counts);
        for (final (i, hash) in batch.indexed) {
          seeders[hash] = view.getUint32(12 * i);
        }
      }
      return seeders;
    }().timeout(timeout);
  } finally {
    expired = true;
    socket?.close();
  }
}

/// The protocol's fixed connect id, 0x41727101980.
const _connectHeader = [0, 0, 4, 0x17, 0x27, 0x10, 0x19, 0x80];

List<int> _bytes(String hash) => [
  for (var i = 0; i < hash.length; i += 2)
    int.parse(hash.substring(i, i + 2), radix: 16),
];

/// One request at a time on [socket], matched to replies by transaction id.
class _Exchange {
  _Exchange(this.socket, this.address, this.port) {
    socket.listen(
      (event) {
        if (event != RawSocketEvent.read) return;
        for (
          var packet = socket.receive();
          packet != null;
          packet = socket.receive()
        ) {
          if (packet.address == address && packet.port == port) {
            _receive(packet.data);
          }
        }
      },
      onError: (Object error, StackTrace stack) {
        if (!(_reply?.isCompleted ?? true)) _reply!.completeError(error, stack);
      },
    );
  }

  final RawDatagramSocket socket;
  final InternetAddress address;
  final int port;
  static const _resendAfter = Duration(milliseconds: 600);
  final _random = Random.secure();
  Completer<Uint8List>? _reply;
  int _action = 0, _transaction = 0, _minimum = 0;

  Future<Uint8List> ask({
    required int action,
    required List<int> header,
    List<int> body = const [],
    required int minimum,
  }) async {
    final reply = _reply = Completer<Uint8List>();
    _action = action;
    _minimum = minimum;
    _transaction = _random.nextInt(1 << 32);
    final ids = ByteData(8)
      ..setUint32(0, action)
      ..setUint32(4, _transaction);
    final packet = [...header, ...ids.buffer.asUint8List(), ...body];
    socket.send(packet, address, port);
    // UDP may drop either direction; ask once more before giving up.
    final resend = Timer(
      _resendAfter,
      () => socket.send(packet, address, port),
    );
    try {
      return await reply.future;
    } finally {
      resend.cancel();
    }
  }

  void _receive(Uint8List data) {
    final reply = _reply;
    if (reply == null || reply.isCompleted || data.length < 8) return;
    final view = ByteData.sublistView(data);
    if (view.getUint32(4) != _transaction) return;
    final action = view.getUint32(0);
    if (action == 3) {
      reply.completeError(
        SocketException(
          'Tracker refused: ${String.fromCharCodes(data.skip(8).take(100))}',
        ),
      );
    } else if (action == _action && data.length >= 8 + _minimum) {
      reply.complete(Uint8List.sublistView(data, 8));
    }
  }
}
