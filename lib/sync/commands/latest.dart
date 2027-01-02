import 'dart:async';

import '../../shared/throttle.dart';
import 'sender.dart';

/// Sends one command over and over where only the newest matters, as a drag
/// on a scrubber does: at most one per [interval], and always the last.
class LatestCommand {
  LatestCommand(
    this._sender,
    this.deviceId,
    this.name, {
    this.expires = CommandSender.defaultExpiry,
    this.interval = const Duration(milliseconds: 100),
    this.waits = false,
  });

  final CommandSender _sender;
  final String deviceId;
  final String name;
  final Duration expires;
  final Duration interval;

  /// See [CommandSender.send].
  final bool waits;

  late final _throttle = Throttle(interval, _sendNext);
  _Next? _next;
  SentCommand? _sent;

  /// [CommandStatus.superseded] when a newer one took its place.
  Future<CommandResult> send(Map<String, dynamic> arguments, {int? epoch}) {
    _next?.result.complete(const CommandResult(CommandStatus.superseded));
    final next = _next = (
      arguments: arguments,
      epoch: epoch,
      result: Completer<CommandResult>(),
    );
    _throttle();
    return next.result.future;
  }

  bool _sendNext() {
    final next = _next;
    if (next == null) return false;
    _next = null;
    // Or its retry could land after this one and undo it.
    _sent?.supersede();
    final sent = _sent = _sender.begin(
      deviceId,
      name,
      arguments: next.arguments,
      epoch: next.epoch,
      expires: expires,
      waits: waits,
    );
    next.result.complete(sent.result);
    return true;
  }
}

typedef _Next = ({
  Map<String, dynamic> arguments,
  int? epoch,
  Completer<CommandResult> result,
});
