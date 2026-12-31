import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../link/link.dart';
import '../live/peer_topics.dart';
import 'session_topic.dart';
import 'shared_session.dart';

/// What every linked device plays, by device id. Without one that another
/// device has taken over since.
final linkedSessionsProvider = Provider<Map<String, SharedSession>>((ref) {
  // As text, which compares by content.
  final playing = ref.watch(
    peerTopicsProvider.select(
      (devices) => [
        for (final MapEntry(:key, :value) in devices.entries)
          if (value[sessionTopic.name] != null) key,
      ].join('\n'),
    ),
  );
  final sessions = {
    if (playing.isNotEmpty)
      for (final id in playing.split('\n'))
        id: ?ref.watch(sessionTopic.from(id)),
  };
  return Map.unmodifiable({
    for (final MapEntry(:key, value: session) in sessions.entries)
      if (!sessions.values.any(
        (s) => s.id == session.id && s.epoch > session.epoch,
      ))
        key: session,
  });
});

extension SessionPosition on LinkHub {
  /// Where [session] on [deviceId] is right now. Its anchor is on that
  /// device's clock, so it stands still until the link has measured that.
  Duration positionOf(String deviceId, SharedSession session) {
    final offset = links[deviceId]?.clockOffset;
    final position = offset == null
        ? session.anchor.position
        : session.anchor.positionAt(now + offset);
    final end = session.duration;
    return end > Duration.zero && position > end ? end : position;
  }
}
