import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/player/playback_controls.dart';
import 'package:sentorr/player/session.dart';
import 'package:sentorr/sync/link/link.dart';
import 'package:sentorr/sync/live/publisher.dart';
import 'package:sentorr/sync/session/session_host.dart';
import 'package:sentorr/sync/session/session_topic.dart';
import 'package:sentorr/sync/session/shared_session.dart';

import '../support/memory_links.dart';
import '../support/tv.dart';
import 'player_tv_support.dart';

/// The app's own player rather than a pretend one.
void main() {
  playerTest('an open player is offered to linked devices', (
    tester,
    player,
  ) async {
    await player.open();
    final host = player.container.read(sessionHostProvider);
    expect(host.current, isNotNull);
    expect(host.controls!.local!.engine, player.engine);

    player.container.read(playerSessionProvider.notifier).close();
    expect(host.current, isNull);
    await settleTv(tester);
    expect(host.controls, isNull);
  });

  playerTest('what it plays can be read, and stops with it', (
    tester,
    player,
  ) async {
    await player.open();
    final hub = MemoryHub('tv');
    final (toPhone, _) = connectHubs(hub, MemoryHub('phone'));
    final publisher = LivePublisher();
    final host = SessionHost(hub, publisher);
    final detach = host.attach(player.container.read(playbackControlsProvider));
    publisher.linkOpened(toPhone);
    final sent = toPhone.sent.whereType<LiveMessage>();
    final session = sessionTopic.decode(sent.single.data!)!;
    expect(session.item.id, 'tt101');
    expect(session.status, SessionStatus.playing);
    expect(session.anchor.position, const Duration(minutes: 10));

    player.container.read(playerSessionProvider.notifier).close();
    await settleTv(tester);
    expect(sent.last.data, isNull);
    detach();
    host.dispose();
    publisher.dispose();
  });
}
