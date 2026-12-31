import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'commands/receiver.dart';
import 'commands/sender.dart';
import 'link/dispatcher.dart';
import 'link/link.dart';
import 'live/peer_topics.dart';
import 'live/publisher.dart';

/// Joins live topics and commands to the links. Read once at startup, after
/// command handlers are registered: until then nothing is sent or received,
/// and a command that beats its handler is answered as unsupported.
final linkLayerProvider = Provider<LinkDispatcher>((ref) {
  final dispatcher = LinkDispatcher(ref.watch(linkHubProvider), [
    ref.watch(livePublisherProvider),
    ref.watch(peerTopicsProvider.notifier),
    ref.watch(commandReceiverProvider),
    ref.watch(commandSenderProvider),
  ]);
  ref.onDispose(dispatcher.dispose);
  dispatcher.start();
  return dispatcher;
});
