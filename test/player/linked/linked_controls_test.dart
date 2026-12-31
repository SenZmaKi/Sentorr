import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/imdb/models.dart';
import 'package:sentorr/player/linked/linked_controls.dart';
import 'package:sentorr/player/linked/linked_player.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/sync/commands/receiver.dart';
import 'package:sentorr/sync/link/link.dart';
import 'package:sentorr/sync/session/shared_session.dart';

import '../../support/linked_devices.dart';
import '../../support/linked_tv.dart';

final _item = PlaybackItem(
  title: ImdbTitle(id: 'tt1', title: 'One'),
);
final _next = PlaybackItem(
  title: ImdbTitle(id: 'tt2', title: 'Two'),
);

/// Playback on a TV, as a phone's controls have it.
void main() {
  Future<(LinkedTv, LinkedPlaybackControls)> open(LinkedDevices d) async {
    // The TV's clock is an hour ahead.
    d.tv.hub.now = const Duration(hours: 1);
    final (toTv, _) = d.connect();
    toTv.clockOffset = const Duration(hours: 1);
    final tv = LinkedTv(d.tv.container, [_item, _next])..says(at: d.tv.hub.now);
    await d.pass(settle);
    final sub = d.phone.container.listen(linkedControlsProvider, (_, _) {});
    return (tv, sub.read()!);
  }

  testLinked('the position follows the other device’s clock', (d) async {
    final (_, controls) = await open(d);
    expect(controls.position.value, const Duration(minutes: 10) + settle);
    // Nothing runs, or the test would end with a timer, until it is watched.
    var heard = 0;
    void listen() => heard++;
    await d.pass(const Duration(seconds: 1));
    controls.position.addListener(listen);
    await d.pass(const Duration(seconds: 1));
    expect(heard, 5);
    expect(
      controls.position.value,
      const Duration(minutes: 10, seconds: 2) + settle,
    );
    controls.position.removeListener(listen);
  });

  testLinked('a press holds over what was said before it', (d) async {
    final (tv, controls) = await open(d);
    controls.pause();
    expect(controls.playing.value, isFalse);
    final at = controls.position.value;
    // Said before the press arrived, or by a player slow to follow.
    tv.says(at: d.tv.hub.now, volume: 90);
    await d.pass(settle);
    expect(tv.asked, ['pause']);
    expect(tv.received.single.epoch, 1);
    expect(tv.received.single.arguments, {'session': 's1'});
    expect(controls.volume.value, 90);
    expect(controls.playing.value, isFalse);
    expect(controls.position.value, at);
    tv.says(status: SessionStatus.paused, position: at);
    await d.pass(const Duration(seconds: 1));
    expect(controls.playing.value, isFalse);

    // Once it has had its time, what the device says stands.
    controls.play();
    await d.pass(settle);
    expect(controls.playing.value, isTrue);
    await d.pass(const Duration(milliseconds: 500));
    expect(controls.playing.value, isFalse);
  });

  testLinked('a refusal shows the truth at once, and why', (d) async {
    final (tv, controls) = await open(d);
    final problems = <String>[];
    controls.problems.listen(problems.add);
    tv.answer = (_) => const CommandReply.refused('Not now.');
    controls.setVolume(40);
    expect(controls.volume.value, 40);
    await d.pass(const Duration(milliseconds: 20));
    expect(controls.volume.value, 100);
    controls.next();
    expect(controls.session.value!.current!.id, 'tt2');
    await d.pass(const Duration(milliseconds: 20));
    expect(controls.session.value!.current!.id, 'tt1');
    expect(problems, ['Not now.', 'Not now.']);
    await d.pass(settle);
  });

  testLinked('a press nobody answers is taken back', (d) async {
    final (_, controls) = await open(d);
    d.phone.hub.links['tv']!.dropAll();
    controls.pause();
    await d.pass(const Duration(seconds: 2));
    expect(controls.playing.value, isFalse);
    await d.pass(const Duration(milliseconds: 1200));
    expect(controls.playing.value, isTrue);
  });

  testLinked('an older press’s refusal leaves the newer one', (d) async {
    final (tv, controls) = await open(d);
    tv.answer = (c) => c.name == 'session.pause'
        ? const CommandReply.refused('No.')
        : const CommandReply.done();
    controls
      ..pause()
      ..play();
    await d.pass(const Duration(milliseconds: 20));
    expect(controls.playing.value, isTrue);
    await d.pass(const Duration(seconds: 1));
  });

  testLinked('a drag sends few seeks and ends on the last', (d) async {
    final (tv, controls) = await open(d);
    for (var i = 1; i <= 30; i++) {
      controls.seek(Duration(minutes: 20, seconds: i));
      await d.pass(const Duration(milliseconds: 10));
    }
    expect(controls.position.value, const Duration(minutes: 20, seconds: 30));
    await d.pass(settle);
    expect(tv.received.length, lessThan(8));
    expect(tv.received.last.arguments['positionMs'], 1230000);
    await d.pass(const Duration(seconds: 1));
  });

  testLinked('muting shows the level the player answers with', (d) async {
    final (tv, controls) = await open(d);
    tv
      ..says(volume: 0, at: d.tv.hub.now)
      ..answer = (_) => const CommandReply.done({'volume': 65});
    await d.pass(settle);
    final level = controls.toggleMute();
    await d.pass(const Duration(milliseconds: 20));
    expect(await level, 65);
    expect(controls.volume.value, 65);
    expect(tv.received.single.arguments['muted'], isFalse);
    await d.pass(const Duration(seconds: 1));
  });
}

extension on PeerLink {
  void dropAll() => (this as dynamic).drop = (LinkMessage _) => true;
}
