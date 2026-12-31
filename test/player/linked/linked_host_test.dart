import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/player/linked/linked_player.dart';
import 'package:sentorr/player/playback_controls.dart';
import 'package:sentorr/sync/session/session_host.dart';

import '../../support/fake_controls.dart';
import '../../support/fake_sync.dart';
import '../../support/linked_devices.dart';
import '../../support/open_player.dart';

/// Both real ends: what a phone shows and asks, and a TV that shares its
/// player and obeys. Only the TV's player is pretend.
void main() {
  testLinked('a phone drives what a TV plays, and both agree', (d) async {
    final tv = FakeControls(openPlayer())
      ..captions.value = const PlaybackCaptions(
        tracks: [CaptionTrack('c1', 'English')],
      );
    final detach = d.tv.container.read(sessionHostProvider).attach(tv);
    final (toTv, _) = d.connect();
    toTv.clockOffset = Duration.zero;
    await d.pass(settle);
    final phone = d.phone.container
        .listen(linkedControlsProvider, (_, _) {})
        .read()!;
    String? shown() => phone.session.value?.current?.id;
    expect((shown(), phone.playing.value), ('ep1', true));

    // Each shows at once, and is still so long after the TV has answered.
    Future<void> press(
      void Function(PlaybackControls phone) command,
      Object? Function(PlaybackControls of) value,
      Object? becomes,
    ) async {
      command(phone);
      expect(value(phone), becomes, reason: 'at once');
      await d.pass(const Duration(seconds: 2));
      expect(value(tv), becomes, reason: 'on the TV');
      expect(value(phone), becomes, reason: 'still');
    }

    await press((p) => p.pause(), (p) => p.playing.value, false);
    const middle = Duration(minutes: 20);
    await press((p) => p.seek(middle), (p) => p.position.value, middle);
    await press((p) => p.setVolume(40), (p) => p.volume.value, 40);
    await press((p) => p.setSpeed(1.5), (p) => p.speed.value, 1.5);
    await press(
      (p) => p.chooseCaptions('c1'),
      (p) => p.captions.value.enabled,
      true,
    );
    await press((p) => p.next(), (p) => p.session.value?.current?.id, 'ep2');
    await press((p) => p.jump(2), (p) => p.session.value?.current?.id, 'ep3');
    await press((p) => p.play(), (p) => p.playing.value, true);

    // And the other way: its own remote.
    await tv.pause();
    await d.pass(settle);
    expect(phone.playing.value, isFalse);

    phone.close();
    await d.pass(settle);
    expect(tv.session.value, isNull);
    expect(d.phone.container.read(linkedPlaybackProvider), isNull);
    detach();
  }, onPhone: syncOverrides());
}
