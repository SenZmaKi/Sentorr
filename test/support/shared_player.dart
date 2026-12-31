import 'package:sentorr/imdb/models.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/player/queue_builder.dart';
import 'package:sentorr/player/session.dart';
import 'package:sentorr/sync/commands/sender.dart';
import 'package:sentorr/sync/session/commands.dart';
import 'package:sentorr/sync/session/linked_sessions.dart';
import 'package:sentorr/sync/session/session_host.dart';
import 'package:sentorr/sync/session/shared_session.dart';

import 'linked_devices.dart';

/// A player newly opened on [count] episodes.
PlayerSession openPlayer({
  int count = 3,
  int index = 0,
  Map<String, Duration> starts = const {},
}) => PlayerSession(
  request: PlayTitle(ImdbTitle(id: 'tt1', title: 'Show')),
  starts: starts,
  queue: PlayQueue(
    items: [
      for (var i = 1; i <= count; i++)
        PlaybackItem(
          title: ImdbTitle(id: 'ep$i', title: 'Episode $i'),
          series: ImdbTitle(id: 'tt1', title: 'Show'),
          season: 1,
          episode: i,
        ),
    ],
    index: index,
    kind: QueueKind.episodes,
  ),
);

/// A phone watching what the TV shares.
extension SharedPlayer on LinkedDevices {
  SessionHost get host => tv.container.read(sessionHostProvider);

  SharedSession? get seen => phone.container.read(linkedSessionsProvider)['tv'];

  Duration get seenPosition => phone.hub.positionOf('tv', seen!);

  /// From the phone, for the session it sees unless told otherwise.
  Future<CommandResult> send(
    String name, [
    Map<String, dynamic> arguments = const {},
    String? id,
    int? epoch,
  ]) => sendFrom(phone, name, arguments, id ?? seen?.id, epoch ?? seen?.epoch);

  Future<CommandResult> sendFrom(
    LinkedDevice device,
    String name,
    Map<String, dynamic> arguments,
    String? id,
    int? epoch,
  ) => device.container
      .read(commandSenderProvider)
      .send(
        'tv',
        name,
        arguments: {...arguments, SessionCommand.session: id},
        epoch: epoch,
      );
}
