import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/sync/link/link.dart';
import 'package:sentorr/sync/link/socket_link.dart';
import 'package:sentorr/sync/models.dart';

/// Broken, but its stream has not ended yet.
class _BrokenSocket extends Stream<dynamic> implements WebSocket {
  final incoming = StreamController<dynamic>();

  @override
  Future<dynamic> get done => Completer<dynamic>().future;
  @override
  int? get closeCode => null;
  @override
  String? get closeReason => null;

  @override
  void addUtf8Text(List<int> bytes) => throw StateError('StreamSink is closed');

  @override
  StreamSubscription<dynamic> listen(
    void Function(dynamic)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => incoming.stream.listen(
    onData,
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test(
    'writing to a link that just broke is no error, and it closes',
    () async {
      final socket = _BrokenSocket();
      final link = SocketLink(
        socket,
        device: PairedDevice(
          id: 'tv',
          name: 'TV',
          certificatePem: '',
          pairedAt: DateTime(2027),
        ),
        dialledHere: true,
        now: () => Duration.zero,
        authorized: () => true,
      );
      var closed = 0;
      link
        ..open(() => closed++)
        ..send(const LiveRequest('session'));
      expect(closed, 0);
      await socket.incoming.close();
      await link.closed;
      expect(closed, 1);
    },
  );
}
