import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/player/playback_tracks.dart';
import 'package:sentorr/player/stream/stream_status.dart';
import 'package:sentorr/sync/commands/result.dart';
import 'package:sentorr/sync/link_layer.dart';
import 'package:sentorr/sync/session/commands.dart';
import 'package:sentorr/sync/session/shared_session.dart';

import '../../support/fake_controls.dart';
import '../../support/linked_devices.dart';
import '../../support/local_fake_controls.dart';
import '../../support/memory_links.dart';
import '../../support/open_player.dart';
import '../../support/shared_player.dart';

void main() {
  testLinked('every command reaches the player', (d) async {
    final controls = FakeControls(openPlayer());
    controls.tracks.value = const PlaybackTracks(
      audio: [MediaTrack('2', 'French')],
    );
    controls.captions.value = const PlaybackCaptions(
      tracks: [CaptionTrack('file 1', 'French', file: true)],
    );
    d.host.attach(controls);
    d.connect();
    await d.pass(settle);

    Future<void> expectDone(
      String name,
      Map<String, dynamic> arguments,
      String? given,
    ) async {
      controls.commands.clear();
      final result = d.send(name, arguments);
      await d.pass(settle);
      expect((await result).status, CommandStatus.done, reason: name);
      expect(controls.commands, [?given], reason: name);
    }

    await expectDone(SessionCommand.pause, {}, 'pause');
    await expectDone(SessionCommand.play, {}, 'play');
    await expectDone(SessionCommand.seek, {'positionMs': 60000}, 'seek 60');
    await expectDone(SessionCommand.seek, {'positionMs': -5}, 'seek 0');
    await expectDone(SessionCommand.seek, {'positionMs': 1 << 40}, 'seek 2400');
    await expectDone(SessionCommand.speed, {'speed': 1.5}, 'speed 1.5');
    await expectDone(SessionCommand.speed, {'speed': 90}, 'speed 2.0');
    await expectDone(SessionCommand.volume, {'volume': 900}, 'volume 200');
    await expectDone(SessionCommand.mute, {'muted': true}, 'mute');
    await expectDone(SessionCommand.mute, {'muted': true}, null);
    await expectDone(SessionCommand.audio, {'id': '2'}, 'audio 2');
    await expectDone(SessionCommand.caption, {
      'id': 'file 1',
    }, 'captions file 1');
    await expectDone(SessionCommand.captions, {'on': false}, 'captions off');
    await expectDone(SessionCommand.audioDelay, {
      'ms': -200,
    }, 'audio delay -200');
    await expectDone(SessionCommand.captionDelay, {
      'ms': 1 << 40,
    }, 'caption delay 60000');
    await expectDone(SessionCommand.jump, {'item': 'ep3'}, 'jump 2');
    await expectDone(SessionCommand.jump, {'item': 'ep3'}, null);
    await expectDone(SessionCommand.jump, {'item': 'ep1'}, 'jump 0');
    await expectDone(SessionCommand.next, {'after': 'ep1'}, 'next');
    await expectDone(SessionCommand.retryNext, {}, 'retry next');
    await expectDone(SessionCommand.retry, {}, null);
    controls.status.value = const StreamStatus(stage: StreamStage.failed);
    await expectDone(SessionCommand.retry, {}, 'retry');
    await expectDone(SessionCommand.close, {}, 'close');
    expect(d.seen, isNull);
  });

  testLinked('unmuting says what level it went to', (d) async {
    final controls = FakeControls(openPlayer())..volume.value = 0;
    d.host.attach(controls);
    d.connect();
    await d.pass(settle);
    final result = d.send(SessionCommand.mute, {'muted': false});
    await d.pass(settle);
    expect((await result).data['volume'], 100);
  });

  testLinked('a command for what played before does nothing', (d) async {
    final session = openPlayer(), controls = FakeControls(session);
    d.host.attach(controls);
    d.host.openAs(session.request, id: 'film', epoch: 3);
    d.connect();
    await d.pass(settle);
    final results = [
      d.send(SessionCommand.pause, {}, 'another'),
      d.send(SessionCommand.pause, {}, 'film', 2),
      d.send(SessionCommand.jump, {'item': 'ep9'}),
      d.send(SessionCommand.audio, {'id': '9'}),
    ];
    await d.pass(settle);
    for (final result in results) {
      expect((await result).status, CommandStatus.refused);
      expect((await result).reason, endsWith('.'));
    }
    expect(controls.commands, isEmpty);
  });

  testLinked('with nothing playing, only closing succeeds', (d) async {
    d.host;
    d.connect();
    await d.pass();
    final play = d.send(SessionCommand.play, {}, 'gone', 1);
    final close = d.send(SessionCommand.close, {}, 'gone', 1);
    await d.pass(settle);
    expect((await play).status, CommandStatus.refused);
    expect((await close).status, CommandStatus.done);
  });

  testLinked('two devices pressing next skip one item', (d) async {
    final controls = FakeControls(openPlayer(count: 4));
    d.host.attach(controls);
    d.connect();
    final tablet = LinkedDevice('tablet');
    addTearDown(tablet.container.dispose);
    tablet.container.read(linkLayerProvider);
    connectHubs(tablet.hub, d.tv.hub);
    await d.pass(settle);
    final seen = d.seen!;
    final results = [
      for (final device in [d.phone, tablet])
        d.sendFrom(
          device,
          SessionCommand.next,
          {'after': 'ep1'},
          seen.id,
          seen.epoch,
        ),
    ];
    await d.pass(settle);
    for (final result in results) {
      expect((await result).isDone, isTrue);
    }
    expect(controls.commands, ['next']);
    expect(d.seen!.item.id, 'ep2');
  });

  testLinked('a slow seek is answered, and shows where it goes', (d) async {
    final controls = _SlowSeek(openPlayer());
    d.host.attach(controls);
    d.connect();
    await d.pass(settle);
    final result = d.send(SessionCommand.seek, {'positionMs': 1800000});
    controls.buffering.value = true;
    await d.pass(const Duration(milliseconds: 700));
    expect((await result).isDone, isTrue);
    expect(d.seen!.status, SessionStatus.buffering);
    expect(d.seenPosition, const Duration(minutes: 30));

    controls.position.value = const Duration(minutes: 30);
    controls.buffering.value = false;
    await d.pass(settle);
    expect(d.seen!.status, SessionStatus.playing);
  });

  testLinked('play stays refused where the app may not start', (d) async {
    final controls = LocalFakeControls(openPlayer());
    controls.playing.value = false;
    controls.engine.intent.allowed = () => false;
    d.host.attach(controls);
    d.connect();
    await d.pass(settle);
    final result = d.send(SessionCommand.play);
    await d.pass(settle);
    expect((await result).status, CommandStatus.refused);
    expect(controls.commands, isEmpty);
  });
}

class _SlowSeek extends FakeControls {
  _SlowSeek(super.session);

  /// Never done, as while nobody has that part.
  @override
  Future<void> seek(Duration position) => Future.any(const <Future<void>>[]);
}
