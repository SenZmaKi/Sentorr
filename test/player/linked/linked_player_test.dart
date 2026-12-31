import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/imdb/models.dart';
import 'package:sentorr/player/linked/linked_player.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/shared/android_tv.dart';
import 'package:sentorr/sync/models.dart';
import 'package:sentorr/sync/session/shared_session.dart';

import '../../support/fake_sync.dart';
import '../../support/linked_devices.dart';
import '../../support/linked_tv.dart';

/// Which playback elsewhere a phone follows, and for how long.
void main() {
  final paired = PairedDevice(
    id: 'tv',
    name: 'TV',
    certificatePem: '',
    pairedAt: DateTime(2026),
  );

  void testFollowing(
    String name,
    Future<void> Function(LinkedDevices d, LinkedTv tv, ProviderContainer phone)
    run,
  ) => testLinked(name, (d) async {
    final phone = d.phone.container;
    phone.listen(linkedPlaybackProvider, (_, _) {});
    d.connect();
    final tv = LinkedTv(d.tv.container, [
      PlaybackItem(
        title: ImdbTitle(id: 'tt1', title: 'One'),
      ),
    ]);
    await d.pass(settle);
    await run(d, tv, phone);
  }, onPhone: syncOverrides(devices: [paired]));

  testFollowing('a lost link is waited out, then ends it', (
    d,
    tv,
    phone,
  ) async {
    LinkedPlayback? shown() => phone.read(linkedPlaybackProvider);
    tv.says();
    await d.pass(settle);
    expect(shown()?.device.name, 'Living room TV');

    await d.phone.hub.links['tv']!.close();
    await d.pass(const Duration(seconds: 5));
    expect(shown()?.device.inReach, isFalse);
    d.connect();
    await d.pass(settle);
    expect(shown()?.device.inReach, isTrue);
    await d.pass(LinkedPlayer.patience);
    expect(shown(), isNotNull);

    await d.phone.hub.links['tv']!.close();
    await d.pass(LinkedPlayer.patience + settle);
    expect(shown(), isNull);
  });

  testFollowing('it goes as playback there does', (d, tv, phone) async {
    tv.says();
    await d.pass(settle);
    tv.close();
    await d.pass(settle);
    expect(phone.read(linkedPlaybackProvider), isNull);
    tv.says(id: 's2', status: SessionStatus.failed);
    await d.pass(settle);
    expect(phone.read(linkedPlaybackProvider), isNull);
  });

  testFollowing('dismissing is for one session', (d, tv, phone) async {
    tv.says();
    await d.pass(settle);
    phone.read(linkedPlayerProvider.notifier).dismiss();
    tv.says(position: const Duration(minutes: 20));
    await d.pass(settle);
    expect(phone.read(linkedPlaybackProvider), isNull);
    tv.says(id: 's2');
    await d.pass(settle);
    expect(phone.read(linkedPlaybackProvider)?.session.id, 's2');
  });

  testFollowing('a television shows it only when asked', (d, tv, phone) async {
    isAndroidTv = true;
    addTearDown(() => isAndroidTv = false);
    tv.says();
    await d.pass(settle);
    expect(phone.read(linkedPlaybackProvider), isNull);
    expect(phone.read(linkedPlayerProvider.notifier).open('tv'), isTrue);
    expect(phone.read(linkedPlaybackProvider)?.asked, isTrue);
  });
}
