import 'package:sentorr/sync/commands/sender.dart';
import 'package:sentorr/sync/session/commands.dart';
import 'package:sentorr/sync/session/linked_sessions.dart';
import 'package:sentorr/sync/session/session_host.dart';
import 'package:sentorr/sync/session/shared_session.dart';

import 'linked_devices.dart';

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
