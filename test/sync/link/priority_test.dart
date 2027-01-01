import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/sync/link/priority.dart';

void main() {
  test('what is sent first is marked so for the network', () async {
    final apple = Platform.isMacOS;
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final socket = await Socket.connect(server.address, server.port);
    int mark() => socket
        .getRawOption(
          RawSocketOption(
            RawSocketOption.levelIPv4,
            apple ? 3 : 1,
            Uint8List(4),
          ),
        )
        .buffer
        .asByteData()
        .getInt32(0, Endian.host);
    expect(mark(), 0);
    sendFirst(socket);
    expect(mark(), 0xa0);
    socket.destroy();
    await server.close();
  }, skip: Platform.isWindows);
}
