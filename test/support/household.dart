import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/imdb/models.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/sync/link/link.dart';
import 'package:sentorr/sync/link_layer.dart';
import 'package:sentorr/sync/live/publisher.dart';
import 'package:sentorr/sync/models.dart';
import 'package:sentorr/sync/session/device_info.dart';
import 'package:sentorr/sync/session/session_topic.dart';
import 'package:sentorr/sync/session/shared_session.dart';

import 'fake_sync.dart';
import 'memory_links.dart';

/// This device and the ones paired with it, over links in memory.
class Household {
  Household(List<Member> members) {
    container = ProviderContainer(
      overrides: [
        ...syncOverrides(
          name: 'My phone',
          devices: [for (final m in members) m.paired],
        ),
        linkHubProvider.overrideWithValue(hub),
      ],
    )..read(linkLayerProvider);
    addTearDown(container.dispose);
  }

  final hub = MemoryHub('here');
  late final ProviderContainer container;

  void arrive(Member member) => member._link = connectHubs(hub, member.hub).$1;
  void leave(Member member) => member._link!.close();
}

/// A paired device; [playing] is a series or movie it shows.
class Member {
  Member(
    this.name,
    DeviceKind kind, {
    String? playing,
    Set<LinkCapability> capabilities = const {...LinkCapability.values},
  }) : hub = MemoryHub(name, capabilities: capabilities) {
    final container = ProviderContainer(
      overrides: [linkHubProvider.overrideWithValue(hub)],
    )..read(linkLayerProvider);
    addTearDown(container.dispose);
    final publisher = container.read(livePublisherProvider)
      ..publish(deviceInfoTopic, DeviceInfo(name: name, kind: kind));
    if (playing == null) return;
    publisher.publish(
      sessionTopic,
      SharedSession(
        id: 's',
        epoch: 1,
        items: [
          PlaybackItem(
            title: ImdbTitle(id: 'tt1', title: playing),
          ),
        ],
        index: 0,
        status: SessionStatus.playing,
        wanted: true,
        anchor: const PositionAnchor(
          position: Duration.zero,
          rate: 1,
          at: Duration.zero,
        ),
        duration: const Duration(hours: 1),
      ),
    );
  }

  final String name;
  final MemoryHub hub;
  MemoryLink? _link;

  /// Its id is its name.
  PairedDevice get paired => PairedDevice(
    id: name,
    name: name,
    certificatePem: '',
    pairedAt: DateTime(2026),
  );
}
