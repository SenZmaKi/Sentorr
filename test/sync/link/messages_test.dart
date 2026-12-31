import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/sync/link/link.dart';

import '../../support/memory_links.dart';

void main() {
  test('messages reach the other device intact', () async {
    final (toTv, toPhone) = connectHubs(MemoryHub('phone'), MemoryHub('tv'));
    toTv
      ..send(
        const CommandMessage(
          id: 'c1',
          name: 'seek',
          arguments: {'positionMs': 5000},
          epoch: 3,
          expires: Duration(seconds: 5),
        ),
      )
      ..send(const LiveRequest('session'))
      ..send(
        const LiveMessage(
          topic: 'session',
          sequence: 1,
          snapshot: true,
          data: null,
        ),
      );
    await toTv.close();
    final received = await toPhone.messages.toList();
    expect(received.map((m) => m.toJson()), toTv.sent.map((m) => m.toJson()));
  });

  test('an unknown type is ignored and a malformed message is refused', () {
    expect(LinkMessage.fromJson({'type': 'later'}), isNull);
    for (final bad in <Object?>[
      null,
      <String, dynamic>{},
      {'type': 'command', 'id': '', 'name': 'play', 'expiresMs': 1},
      {'type': 'command', 'id': 'a', 'name': 'play', 'expiresMs': 0},
      {'type': 'live', 'topic': 'session', 'sequence': -1, 'snapshot': true},
    ]) {
      expect(() => LinkMessage.fromJson(bad), throwsFormatException);
    }
  });
}
