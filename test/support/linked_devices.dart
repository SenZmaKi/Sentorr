import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/sync/link/link.dart';
import 'package:sentorr/sync/link_layer.dart';

import 'memory_links.dart';

/// A phone and a TV with everything above the link, on a clock the test
/// moves.
class LinkedDevices {
  /// [onPhone] and [onTv] add to what their providers are overridden with.
  LinkedDevices(
    this._tester, {
    List<Override> onPhone = const [],
    List<Override> onTv = const [],
  }) : phone = LinkedDevice('phone', onPhone),
       tv = LinkedDevice('tv', onTv) {
    for (final device in [phone, tv]) {
      device.container.read(linkLayerProvider);
    }
  }

  final WidgetTester _tester;
  final LinkedDevice phone;
  final LinkedDevice tv;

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

  void dispose() {
    phone.container.dispose();
    tv.container.dispose();
  }
}

class LinkedDevice {
  LinkedDevice(String id, [this._overrides = const []]) : hub = MemoryHub(id);

  final MemoryHub hub;
  final List<Override> _overrides;
  late final container = ProviderContainer(
    overrides: [linkHubProvider.overrideWithValue(hub), ..._overrides],
  );
}

void testLinked(
  String name,
  Future<void> Function(LinkedDevices devices) run, {
  List<Override> onPhone = const [],
  List<Override> onTv = const [],
}) {
  // For its fake timers only.
  testWidgets(name, (tester) async {
    final devices = LinkedDevices(tester, onPhone: onPhone, onTv: onTv);
    await run(devices);
    // Here, so a timer left behind fails the test.
    devices.dispose();
  });
}

/// Longer than any interval between sends.
const settle = Duration(milliseconds: 200);

extension SentMessages on MemoryLink {
  Iterable<T> sentOf<T extends LinkMessage>() => sent.whereType<T>();
}
