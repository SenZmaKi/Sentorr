import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/player/stream/stream_status.dart';
import 'package:sentorr/sync/link/link.dart';
import 'package:sentorr/sync/live/publisher.dart';
import 'package:sentorr/sync/session/session_topic.dart';
import 'package:sentorr/sync/session/shared_session.dart';

import '../../support/fake_controls.dart';
import '../../support/linked_devices.dart';
import '../../support/local_fake_controls.dart';
import '../../support/open_player.dart';
import '../../support/shared_player.dart';

const _opening = StreamStatus(stage: StreamStage.preparing);
const _open = StreamStatus(stage: StreamStage.streaming);

void main() {
  testLinked('the session comes with its player and goes with it', (d) async {
    d.host;
    final (link, _) = d.connect();
    await d.pass(settle);
    expect(d.seen, isNull);

    final controls = FakeControls(openPlayer());
    final detach = d.host.attach(controls);
    await d.pass(settle);
    final first = d.seen!;
    expect(first.item.id, 'ep1');
    expect((first.epoch, first.status), (1, SessionStatus.playing));

    controls.next();
    await d.pass(settle);
    expect((d.seen!.id, d.seen!.item.id), (first.id, 'ep2'));

    controls.close();
    await d.pass(settle);
    expect(d.seen, isNull);
    detach();

    d.host.attach(FakeControls(openPlayer()));
    await d.pass(settle);
    expect(d.seen!.id, isNot(first.id));

    await link.close();
    await d.pass(settle);
    expect(d.seen, isNull);
    d.connect();
    await d.pass(settle);
    expect(d.seen, isNotNull);
  });

  testLinked('a minute of playback is all but silent', (d) async {
    final controls = FakeControls(openPlayer());
    d.host.attach(controls);
    final (_, toPhone) = d.connect();
    // Clocks that started at different times.
    d.phone.hub.now = const Duration(hours: 3);
    final ahead = d.tv.hub.now - d.phone.hub.now;
    d.phone.hub.links.values.cast<dynamic>().single.clockOffset = ahead;
    await d.pass(settle);
    toPhone.sent.clear();

    const tick = Duration(milliseconds: 250);
    for (var i = 0; i < 240; i++) {
      await d.pass(tick);
      controls.position.value += tick;
    }
    await d.pass(settle);
    expect(toPhone.sentOf<LiveMessage>().length, lessThanOrEqualTo(1));
    expect(
      (d.seenPosition - controls.position.value).inMilliseconds.abs(),
      lessThan(1000),
    );

    // Something moved it without a word.
    controls.position.value += const Duration(seconds: 30);
    await d.pass(settle);
    expect(
      (d.seenPosition - controls.position.value).inMilliseconds.abs(),
      lessThan(500),
    );
  });

  testLinked('a position stands still whenever the video does', (d) async {
    final controls = FakeControls(openPlayer());
    d.host.attach(controls);
    d.connect();
    Future<void> expectState(SessionStatus status, double rate) async {
      await d.pass(settle);
      expect((d.seen!.status, d.seen!.anchor.rate), (status, rate));
    }

    controls.speed.value = 1.5;
    await expectState(SessionStatus.playing, 1.5);
    controls.buffering.value = true;
    await expectState(SessionStatus.buffering, 0);
    controls.playing.value = false;
    await expectState(SessionStatus.paused, 0);
    controls.buffering.value = false;
    await expectState(SessionStatus.paused, 0);
    controls.playing.value = true;
    await expectState(SessionStatus.playing, 1.5);

    controls.playing.value = false;
    controls.completed.value = true;
    await expectState(SessionStatus.ended, 0);
    controls.playing.value = true;
    await expectState(SessionStatus.ended, 0);
    controls.completed.value = false;
    controls.position.value = Duration.zero;
    await expectState(SessionStatus.playing, 1.5);
    expect(d.seenPosition, lessThan(const Duration(seconds: 1)));

    controls.status.value = const StreamStatus(
      stage: StreamStage.failed,
      problem: 'No one is sharing it.',
    );
    await expectState(SessionStatus.failed, 0);
    expect(d.seen!.problem, 'No one is sharing it.');
  });

  testLinked('a next item never shows as the last one playing', (d) async {
    final controls = LocalFakeControls(
      openPlayer(starts: const {'ep2': Duration(minutes: 5)}),
    );
    d.host.attach(controls);
    d.connect();
    await d.pass(settle);
    expect(d.seen!.status, SessionStatus.playing);

    // The queue moves at once; the player still has the old file, paused
    // by its stop.
    controls.next();
    controls.playing.value = false;
    await d.pass(settle);
    expect(d.seen!.item.id, 'ep2');
    expect((d.seen!.status, d.seen!.wanted), (SessionStatus.preparing, true));
    expect(d.seenPosition, const Duration(minutes: 5));

    controls.status.value = _opening;
    controls.playing.value = true;
    controls.position.value = const Duration(minutes: 5);
    controls.status.value = _open;
    await d.pass(settle);
    expect(d.seen!.status, SessionStatus.playing);

    // Reopened after a lost source, the player forgets where it was.
    controls.status.value = const StreamStatus(stage: StreamStage.reconnecting);
    controls.position.value = controls.duration.value = Duration.zero;
    await d.pass(settle);
    expect(d.seen!.status, SessionStatus.preparing);
    expect(d.seenPosition, greaterThanOrEqualTo(const Duration(minutes: 5)));
    expect(d.seen!.duration, const Duration(minutes: 40));
  });

  testLinked('a queue too long for a message still arrives', (d) async {
    final controls = FakeControls(openPlayer(count: 1200, index: 600));
    d.host.attach(controls);
    d.connect();
    await d.pass(settle);
    expect(d.seen!.item.id, 'ep601');
    expect(d.seen!.items.length, lessThan(200));
    expect(d.seen!.more, isTrue);

    controls.jump(1199);
    await d.pass(settle);
    expect((d.seen!.item.id, d.seen!.more), ('ep1200', false));
  });

  testLinked('playback that moved on pauses here', (d) async {
    final session = openPlayer(), controls = FakeControls(session);
    d.host.attach(controls);
    d.host.openAs(session.request, id: 'film', epoch: 2);
    d.connect();
    await d.pass(settle);
    expect((d.seen!.id, d.seen!.epoch), ('film', 2));

    final elsewhere = d.phone.container
        .read(livePublisherProvider)
        .publish(sessionTopic, _on('film', 1));
    await d.pass(settle);
    expect(controls.commands, isEmpty);

    elsewhere.update(_on('film', 3));
    await d.pass(settle);
    expect(controls.commands, ['pause']);
    expect(d.host.movedAway, isTrue);
    expect(d.seen, isNull);

    // Played here on purpose, it is a session of its own.
    await controls.play();
    await d.pass(settle);
    expect(d.seen!.id, isNot('film'));
    expect(controls.commands, ['pause', 'play']);
  });
}

SharedSession _on(String id, int epoch) => SharedSession(
  id: id,
  epoch: epoch,
  items: [openPlayer().current!],
  index: 0,
  kind: QueueKind.episodes,
  status: SessionStatus.playing,
  wanted: true,
  anchor: const PositionAnchor(
    position: Duration.zero,
    rate: 1,
    at: Duration.zero,
  ),
  duration: const Duration(minutes: 40),
);
