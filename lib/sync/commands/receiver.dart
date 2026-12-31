import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../link/dispatcher.dart';
import '../link/link.dart';

final _log = Logger('sentorr.sync.commands');

final commandReceiverProvider = Provider<CommandReceiver>((ref) {
  final hub = ref.watch(linkHubProvider);
  return CommandReceiver(() => hub.now);
});

/// Does one thing for another device. Throwing answers with a general
/// failure; return [CommandReply.failed] to say what went wrong.
typedef CommandHandler = FutureOr<CommandReply> Function(
  ReceivedCommand command,
);

class ReceivedCommand {
  ReceivedCommand._(this._now, this.deviceId, CommandMessage message)
    : name = message.name,
      arguments = message.arguments,
      epoch = message.epoch,
      _deadline = _now() + message.expires;

  final Duration Function() _now;
  final Duration _deadline;

  /// The device that asked.
  final String deviceId;
  final String name;
  final Map<String, dynamic> arguments;
  final int? epoch;

  /// For a handler that waits for something first, to check before acting.
  bool get isExpired => _now() >= _deadline;
}

class CommandReply {
  const CommandReply.done([this.data = const {}])
    : outcome = CommandOutcome.done,
      reason = null;
  const CommandReply.refused(String this.reason)
    : outcome = CommandOutcome.refused,
      data = const {};
  const CommandReply.failed(String this.reason)
    : outcome = CommandOutcome.failed,
      data = const {};
  const CommandReply.expired()
    : outcome = CommandOutcome.expired,
      reason = 'That took too long to arrive.',
      data = const {};
  const CommandReply._unsupported()
    : outcome = CommandOutcome.unsupported,
      reason = 'That device cannot do this.',
      data = const {};

  final CommandOutcome outcome;

  /// Shown to the viewer.
  final String? reason;
  final Map<String, dynamic> data;
}

/// Runs what linked devices ask for, each command once.
class CommandReceiver implements LinkHandler {
  CommandReceiver(this._now);

  /// Per device: more than it can have waiting at ten a second.
  static const maxRemembered = 256;
  static const _longestRemembered = Duration(minutes: 10);

  /// A repeat sent just before its expiry may still be on its way.
  static const _grace = Duration(minutes: 1);

  final Duration Function() _now;
  final _handlers = <String, CommandHandler>{};
  final _links = <String, PeerLink>{};

  /// By device, then command id. Outlives the link, since a
  /// command is repeated on the next one.
  final _seen = <String, Map<String, _Seen>>{};

  /// Answers commands called [name] until the returned function is called.
  void Function() handle(String name, CommandHandler handler) {
    if (_handlers.containsKey(name)) {
      throw StateError('$name already has a handler');
    }
    _handlers[name] = handler;
    return () {
      if (_handlers[name] == handler) _handlers.remove(name);
    };
  }

  @override
  void linkOpened(PeerLink link) => _links[link.deviceId] = link;

  @override
  void linkClosed(PeerLink link) => _links.remove(link.deviceId);

  @override
  void linkMessage(PeerLink link, LinkMessage message) {
    if (message is! CommandMessage) return;
    final seen = _seen.putIfAbsent(link.deviceId, () => {});
    final before = seen[message.id];
    if (before != null) {
      // Still running: it answers when it ends.
      if (before.result case final result?) link.send(result);
      return;
    }
    final keep = message.expires < _longestRemembered
        ? message.expires
        : _longestRemembered;
    final entry = seen[message.id] = _Seen(_now() + keep + _grace);
    unawaited(_run(link.deviceId, message, entry));
  }

  Future<void> _run(String from, CommandMessage message, _Seen entry) async {
    final command = ReceivedCommand._(_now, from, message);
    final reply = await _reply(command);
    if (reply.outcome != CommandOutcome.done) {
      _log.info(
        '${command.name} from $from: ${reply.outcome.name}, ${reply.reason}',
      );
    }
    final result = entry.result = ResultMessage(
      id: message.id,
      outcome: reply.outcome,
      reason: reply.reason,
      data: reply.data,
    );
    final seen = _seen[from]!;
    // Oldest by when it ended, so a slow one is not forgotten at once.
    seen
      ..remove(message.id)
      ..[message.id] = entry;
    _forget(seen);
    // The link it came on may have been replaced meanwhile.
    _links[from]?.send(result);
  }

  Future<CommandReply> _reply(ReceivedCommand command) async {
    if (command.isExpired) return const CommandReply.expired();
    final handler = _handlers[command.name];
    if (handler == null) return const CommandReply._unsupported();
    try {
      final reply = await handler(command);
      // Fails here, where it can be answered, rather than in the transport.
      jsonEncode(reply.data);
      return reply;
    } catch (error, stack) {
      _log.warning(
        '${command.name} from ${command.deviceId} failed',
        error,
        stack,
      );
      return const CommandReply.failed('That did not work on that device.');
    }
  }

  /// Drops results nothing will ask for again, then the oldest over the
  /// limit. What still runs stays, or a repeat would run it twice.
  void _forget(Map<String, _Seen> seen) {
    final now = _now();
    seen.removeWhere((_, e) => e.result != null && now >= e.until);
    final finished = [
      for (final MapEntry(:key, :value) in seen.entries)
        if (value.result != null) key,
    ];
    finished.take(max(0, finished.length - maxRemembered)).forEach(seen.remove);
  }
}

class _Seen {
  _Seen(this.until);
  final Duration until;

  /// Null while it runs.
  ResultMessage? result;
}
