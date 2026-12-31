import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../link/dispatcher.dart';
import '../link/link.dart';

final _log = Logger('sentorr.sync.live');

/// By device id, then topic. Read through `LiveTopic.from`.
typedef PeerTopicsState = Map<String, Map<String, Map<String, dynamic>?>>;

final peerTopicsProvider = NotifierProvider<PeerTopics, PeerTopicsState>(
  PeerTopics.new,
);

/// What linked devices publish, for as long as they are linked.
class PeerTopics extends Notifier<PeerTopicsState> implements LinkHandler {
  /// The last sequence by device and topic; null while a snapshot is awaited.
  final _sequences = <String, Map<String, int?>>{};

  @override
  PeerTopicsState build() => const {};

  @override
  void linkOpened(PeerLink link) => _sequences[link.deviceId] = {};

  @override
  void linkMessage(PeerLink link, LinkMessage message) {
    if (message is! LiveMessage) return;
    final id = link.deviceId, topic = message.topic;
    final sequences = _sequences[id];
    if (sequences == null) return;
    final held = state[id]?[topic];
    if (!message.snapshot) {
      final last = sequences[topic];
      if (last == null && sequences.containsKey(topic)) return;
      if (last == null || message.sequence != last + 1) {
        _log.info(
          'Missed changes to $topic from $id: had $last, got '
          '${message.sequence}. Asking for all of it',
        );
        sequences[topic] = null;
        link.send(LiveRequest(topic));
        return;
      }
    }
    sequences[topic] = message.sequence;
    final data = message.data;
    state = {
      ...state,
      id: {
        ...?state[id],
        topic: message.snapshot
            ? data
            : ({...?held, ...?data}..removeWhere((_, value) => value == null)),
      },
    };
  }

  @override
  void linkClosed(PeerLink link) {
    _sequences.remove(link.deviceId);
    if (state.containsKey(link.deviceId)) {
      state = {...state}..remove(link.deviceId);
    }
  }
}
