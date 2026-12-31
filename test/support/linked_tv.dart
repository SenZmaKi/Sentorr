import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/player/playback_tracks.dart';
import 'package:sentorr/sync/commands/receiver.dart';
import 'package:sentorr/sync/live/publisher.dart';
import 'package:sentorr/sync/session/commands.dart';
import 'package:sentorr/sync/session/device_info.dart';
import 'package:sentorr/sync/session/session_topic.dart';
import 'package:sentorr/sync/session/shared_session.dart';

/// The other end of the link: publishes the session it is given and records
/// what it is asked, doing nothing about it by itself.
class LinkedTv {
  LinkedTv(this.container, this.items) {
    final publisher = container.read(livePublisherProvider);
    publisher.publish(
      deviceInfoTopic,
      const DeviceInfo(name: 'Living room TV', kind: DeviceKind.tv),
    );
    _session = publisher.publish(sessionTopic);
    for (final name in _names) {
      container.read(commandReceiverProvider).handle(name, (command) {
        received.add(command);
        return answer(command);
      });
    }
  }

  static const _names = [
    SessionCommand.play,
    SessionCommand.pause,
    SessionCommand.seek,
    SessionCommand.speed,
    SessionCommand.volume,
    SessionCommand.mute,
    SessionCommand.audio,
    SessionCommand.caption,
    SessionCommand.captions,
    SessionCommand.audioDelay,
    SessionCommand.captionDelay,
    SessionCommand.jump,
    SessionCommand.next,
    SessionCommand.retry,
    SessionCommand.retryNext,
    SessionCommand.close,
  ];

  final ProviderContainer container;
  final List<PlaybackItem> items;
  late final LivePublication<SharedSession> _session;

  final received = <ReceivedCommand>[];
  List<String> get asked => [
    for (final c in received) c.name.replaceFirst('session.', ''),
  ];

  /// What it answers with.
  CommandReply Function(ReceivedCommand command) answer = (_) =>
      const CommandReply.done();

  /// Publishes a session whose position was [position] just now.
  void says({
    String id = 's1',
    int epoch = 1,
    int index = 0,
    SessionStatus status = SessionStatus.playing,
    bool? wanted,
    Duration position = const Duration(minutes: 10),
    Duration duration = const Duration(hours: 1),
    double volume = 100,
    bool captions = false,
    bool more = false,
    Duration at = Duration.zero,
  }) => _session.update(
    SharedSession(
      id: id,
      epoch: epoch,
      items: items,
      index: index,
      kind: items.first.isEpisode
          ? QueueKind.episodes
          : QueueKind.recommendations,
      more: more,
      status: status,
      wanted: wanted ?? status == SessionStatus.playing,
      anchor: PositionAnchor(
        position: position,
        rate: status == SessionStatus.playing ? 1 : 0,
        at: at,
      ),
      duration: duration,
      volume: volume,
      captions: PlaybackCaptions(
        enabled: captions,
        tracks: const [CaptionTrack('c1', 'English')],
      ),
    ),
  );

  void close() => _session.update(null);
}
