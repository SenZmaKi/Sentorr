import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/sync/link/link.dart';
import 'package:sentorr/sync/link_layer.dart';

import 'memory_links.dart';

/// A phone and a TV with everything above the link, on a clock the test
/// moves.
class LinkedDevices {
  LinkedDevices._(this._tester);

  final WidgetTester _tester;
  final phone = LinkedDevice('phone');
  final tv = LinkedDevice('tv');

  /// Both ends of a new link: the phone's, then the TV's.
  (MemoryLink, MemoryLink) connect() => connectHubs(phone.hub, tv.hub);

  /// Delivers what was sent, then lets [duration] pass on both devices.
  Future<void> pass([Duration duration = Duration.zero]) async {
    const step = Duration(milliseconds: 10);
    await _tester.pump();
    for (var gone = Duration.zero; gone < duration; gone += step) {
      phone.hub.now += step;
      tv.hub.now += step;
      await _tester.pump(step);
    }
    await _tester.pump();
  }
}

class LinkedDevice {
  LinkedDevice(String id) : hub = MemoryHub(id);

  final MemoryHub hub;
  late final container = ProviderContainer(
    overrides: [linkHubProvider.overrideWithValue(hub)],
  );
}

void testLinked(String name, Future<void> Function(LinkedDevices devices) run) {
  // For its fake timers only.
  testWidgets(name, (tester) async {
    final devices = LinkedDevices._(tester);
    final containers = [devices.phone.container, devices.tv.container];
    for (final container in containers) {
      container.read(linkLayerProvider);
    }
    await run(devices);
    // Here, so a timer left behind fails the test.
    for (final container in containers) {
      container.dispose();
    }
  });
}

/// Longer than any interval between sends.
const settle = Duration(milliseconds: 200);

extension SentMessages on MemoryLink {
  Iterable<T> sentOf<T extends LinkMessage>() => sent.whereType<T>();
}
