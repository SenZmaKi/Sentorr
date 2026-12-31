import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/sync/link/link.dart';
import 'package:sentorr/sync/live/peer_topics.dart';
import 'package:sentorr/sync/live/publisher.dart';
import 'package:sentorr/sync/live/topic.dart';

import '../../support/linked_devices.dart';

typedef _Playing = ({String title, int position, String? caption});

final _playing = LiveTopic<_Playing>(
  'playing',
  encode: (v) => {
    'title': v.title,
    'position': v.position,
    'caption': v.caption,
  },
  decode: (json) => (
    title: json['title'] as String,
    position: json['position'] as int,
    caption: json['caption'] as String?,
  ),
);

_Playing _at(int position, {String title = 'Heat', String? caption}) =>
    (title: title, position: position, caption: caption);

extension on LinkedDevices {
  LivePublication<_Playing> publish([_Playing? value]) =>
      tv.container.read(livePublisherProvider).publish(_playing, value);

  /// What the phone sees on the TV.
  _Playing? get seen => phone.container.read(_playing.from('tv'));
}

void main() {
  testLinked('a new link gets everything, then only what changed', (d) async {
    final publication = d.publish(_at(1, caption: 'Hi'));
    final (_, toPhone) = d.connect();
    await d.pass();
    expect(d.seen, _at(1, caption: 'Hi'));

    publication.update(_at(2));
    await d.pass(settle);
    expect(d.seen, _at(2));
    publication.update(_at(2));
    await d.pass(settle);

    final [snapshot, change] = toPhone.sentOf<LiveMessage>().toList();
    expect(snapshot.snapshot, isTrue);
    expect(change.snapshot, isFalse);
    expect(change.sequence, snapshot.sequence + 1);
    expect(change.data, {'position': 2, 'caption': null});
  });

  testLinked('a topic ends, and starts again', (d) async {
    d.connect();
    final first = d.publish(_at(1));
    await d.pass();
    expect(d.seen, _at(1));
    first.update(null);
    await d.pass(settle);
    expect(d.seen, isNull);
    first.update(_at(2));
    await d.pass(settle);
    expect(d.seen, _at(2));

    first.close();
    await d.pass();
    expect(d.seen, isNull);
    d.publish(_at(3));
    first.update(_at(9));
    await d.pass(settle);
    expect(d.seen, _at(3));
  });

  testLinked('a missed change is made up for with one request', (d) async {
    final publication = d.publish(_at(1));
    final (toTv, toPhone) = d.connect();
    await d.pass();

    toPhone.drop = (_) => true;
    publication.update(_at(2, title: 'Ronin'));
    await d.pass(settle);
    toPhone.drop = (_) => false;
    // Lost on the way, so changes keep coming before the snapshot does.
    toTv.drop = (_) => true;
    publication.update(_at(3, title: 'Ronin'));
    await d.pass(settle);
    publication.update(_at(4, title: 'Ronin'));
    await d.pass(settle);
    expect(toTv.sentOf<LiveRequest>(), hasLength(1));
    expect(d.seen, _at(1), reason: 'never half of a change');

    toTv.drop = (_) => false;
    toTv.send(toTv.sentOf<LiveRequest>().single);
    await d.pass();
    expect(d.seen, _at(4, title: 'Ronin'));
    publication.update(_at(5, title: 'Ronin'));
    await d.pass(settle);
    expect(d.seen, _at(5, title: 'Ronin'));
  });

  testLinked('nothing stays when the link closes', (d) async {
    d.publish(_at(1));
    final (toTv, _) = d.connect();
    await d.pass();
    expect(d.seen, isNotNull);
    toTv.close();
    await d.pass();
    expect(d.seen, isNull);
    expect(d.phone.container.read(peerTopicsProvider), isEmpty);
  });

  testLinked('a replaced link cannot disturb the new one', (d) async {
    final publication = d.publish(_at(1));
    final (_, oldToPhone) = d.connect();
    await d.pass();
    // Closes in the same turn, so its end is heard after the new one opens.
    oldToPhone
      ..send(
        const LiveMessage(
          topic: 'playing',
          sequence: 2,
          snapshot: false,
          data: {'position': 99},
        ),
      )
      ..close();
    d.connect();
    await d.pass();
    expect(d.seen, _at(1));
    publication.update(_at(2));
    await d.pass(settle);
    expect(d.seen, _at(2));
  });

  testLinked('a burst is merged and its last value arrives', (d) async {
    final publication = d.publish(_at(0));
    final (_, toPhone) = d.connect();
    await d.pass();
    for (var i = 1; i <= 50; i++) {
      publication.update(_at(i));
      await d.pass(const Duration(milliseconds: 10));
      if (i == 1) expect(d.seen, _at(1), reason: 'the first does not wait');
    }
    await d.pass(settle);
    expect(d.seen, _at(50));
    // The snapshot, then one each 100 ms.
    expect(toPhone.sentOf<LiveMessage>().length, lessThanOrEqualTo(7));
  });

  testLinked('an unreadable value counts as none', (d) async {
    final (_, toPhone) = d.connect();
    toPhone.send(
      const LiveMessage(
        topic: 'playing',
        sequence: 1,
        snapshot: true,
        data: {'title': 7},
      ),
    );
    await d.pass();
    expect(d.phone.container.read(peerTopicsProvider), isNotEmpty);
    expect(d.seen, isNull);
  });
}
