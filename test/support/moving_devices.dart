import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/app/services.dart';
import 'package:sentorr/player/stream/offline_source.dart';
import 'package:sentorr/settings/models.dart';
import 'package:sentorr/sync/link/link.dart';
import 'package:sentorr/sync/link_layer.dart';
import 'package:sentorr/sync/models.dart';
import 'package:sentorr/sync/move/source.dart';
import 'package:sentorr/sync/move/target.dart';
import 'package:sentorr/sync/move/target_media.dart';
import 'package:sentorr/sync/session/session_host.dart';

import 'fake_sync.dart';
import 'memory_links.dart';

import 'moving_player.dart';

export 'moving_player.dart';

/// Two or three devices that can each play, on one clock the test moves.
/// Their players are the real sessions, intent and warm playback over an
/// engine without a native player.
class MovingDevices {
  /// The phone has a page to show when [onPhone] says what else it needs.
  MovingDevices(
    this._tester,
    List<String> names, {
    List<Override>? onPhone,
    List<Override> onTv = const [],
  }) : devices = {
         for (final n in names)
           n: MovingDevice(
             n,
             names,
             page: n == 'phone' && onPhone != null,
             extra: n == 'phone' ? onPhone ?? const [] : onTv,
           ),
       };

  final WidgetTester _tester;
  final Map<String, MovingDevice> devices;
  MovingDevice operator [](String name) => devices[name]!;

  /// Whether two devices were ever heard at once.
  bool clashed = false;

  /// Called every ten milliseconds that pass.
  void Function()? onStep;

  (MemoryLink, MemoryLink) connect(String a, String b) =>
      connectHubs(this[a].hub, this[b].hub);

  Future<void> pass([Duration duration = Duration.zero]) async {
    const step = Duration(milliseconds: 10);
    await _tester.pump();
    for (var gone = Duration.zero; gone < duration; gone += step) {
      for (final device in devices.values) {
        device.hub.now += step;
        device.tick(step);
      }
      await _tester.pump(step);
      onStep?.call();
      clashed |= devices.values.where((d) => d.sounds).length > 1;
    }
    await _tester.pump();
  }

  void dispose() {
    for (final device in devices.values) {
      device.container.dispose();
    }
  }
}

class MovingDevice extends MovingPlayer {
  MovingDevice(
    this.id,
    List<String> all, {
    super.page,
    List<Override> extra = const [],
  }) : hub = MemoryHub(id) {
    container = ProviderContainer(
      overrides: [
        ...syncOverrides(
          id: id,
          name: id,
          devices: [
            for (final other in all)
              if (other != id)
                PairedDevice(
                  id: other,
                  name: other,
                  certificatePem: '',
                  pairedAt: DateTime(2026),
                ),
          ],
        ),
        linkHubProvider.overrideWithValue(hub),
        initialSettingsProvider.overrideWithValue(const AppSettings()),
        moveMediaProvider.overrideWithValue(
          (offer, from) => PeerFile(Uri.parse('http://127.0.0.1/$from'), from),
        ),
        ...overrides,
        ...extra,
      ],
    );
    container
      ..read(sessionHostProvider)
      ..read(moveSourceProvider)
      ..read(moveTargetProvider)
      ..read(linkLayerProvider);
  }

  final String id;
  final MemoryHub hub;
}

/// [run] with a phone playing at ten minutes, linked to an idle TV.
void testMove(
  String name,
  Future<void> Function(MovingDevices devices) run, {
  List<String> names = const ['phone', 'tv'],
}) => testWidgets(name, (tester) async {
  final devices = MovingDevices(tester, names);
  for (final (i, a) in names.indexed) {
    for (final b in names.skip(i + 1)) {
      devices.connect(a, b);
    }
  }
  devices['phone'].play();
  await devices.pass(const Duration(milliseconds: 500));
  expect(devices['phone'].plays, isTrue);
  await run(devices);
  devices.dispose();
  await tester.pump(const Duration(minutes: 2));
});
