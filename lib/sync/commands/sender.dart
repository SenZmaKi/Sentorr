import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../link/dispatcher.dart';
import '../link/link.dart';
import 'result.dart';

export 'result.dart';

final _log = Logger('sentorr.sync.commands');

final commandSenderProvider = Provider<CommandSender>((ref) {
  final hub = ref.watch(linkHubProvider);
  final sender = CommandSender(() => hub.now);
  ref.onDispose(sender.dispose);
  return sender;
});

/// Asks linked devices to do things.
class CommandSender implements LinkHandler {
  CommandSender(this._now);

  static const defaultExpiry = Duration(seconds: 5);
  static const _retry = Duration(seconds: 1);

  /// A link that says nothing for this long to a command is replaced.
  static const _silence = Duration(seconds: 2);

  final Duration Function() _now;
  final _links = <String, PeerLink>{};

  /// By id, oldest first, so a new link repeats them in order.
  final _waiting = <String, SentCommand>{};

  /// Never throws for what happens on the way; see [CommandResult.status].
  /// Within [expires] it survives a lost answer and a replaced link, and with
  /// [waits] also starts without one.
  Future<CommandResult> send(
    String deviceId,
    String name, {
    Map<String, dynamic> arguments = const {},
    int? epoch,
    Duration expires = defaultExpiry,
    bool waits = false,
  }) => begin(
    deviceId,
    name,
    arguments: arguments,
    epoch: epoch,
    expires: expires,
    waits: waits,
  ).result;

  /// [send], for a caller that may want to give up on it.
  SentCommand begin(
    String deviceId,
    String name, {
    Map<String, dynamic> arguments = const {},
    int? epoch,
    Duration expires = defaultExpiry,
    bool waits = false,
  }) {
    final command = SentCommand._(
      this,
      id: _newId(),
      deviceId: deviceId,
      name: name,
      // A copy, since a retry must ask for the same thing.
      arguments: jsonDecode(jsonEncode(arguments)) as Map<String, dynamic>,
      epoch: epoch,
      deadline: _now() + expires,
    );
    if (!waits && !_links.containsKey(deviceId)) {
      command._finish(
        const CommandResult(
          CommandStatus.unreachable,
          reason: 'That device is not connected.',
        ),
      );
    } else {
      _waiting[command.id] = command;
      _transmit(command);
    }
    return command;
  }

  /// Sends [command] if it can, and again until it is answered or too late.
  void _transmit(SentCommand command) {
    command._timer?.cancel();
    final left = command._deadline - _now();
    if (left < const Duration(milliseconds: 1)) {
      command._finish(
        const CommandResult(
          CommandStatus.unanswered,
          reason: 'That device did not answer.',
        ),
      );
      return;
    }
    // Set first: a transport may answer before send returns.
    command._timer = Timer(left < _retry ? left : _retry, () {
      // Silence may mean the link is dead, and only a new one would help.
      unawaited(_links[command.deviceId]?.check(within: _silence));
      _transmit(command);
    });
    _links[command.deviceId]?.send(
      CommandMessage(
        id: command.id,
        name: command.name,
        arguments: command._arguments,
        epoch: command._epoch,
        expires: left,
      ),
    );
  }

  @override
  void linkOpened(PeerLink link) {
    _links[link.deviceId] = link;
    for (final command in [..._waiting.values]) {
      if (command.deviceId == link.deviceId) _transmit(command);
    }
  }

  @override
  void linkMessage(PeerLink link, LinkMessage message) {
    if (message is! ResultMessage) return;
    final command = _waiting[message.id];
    // Unknown when a retry was answered twice.
    if (command == null || command.deviceId != link.deviceId) return;
    command._finish(CommandResult.answer(message));
  }

  @override
  void linkClosed(PeerLink link) => _links.remove(link.deviceId);

  void dispose() {
    _links.clear();
    for (final command in [..._waiting.values]) {
      command._finish(const CommandResult(CommandStatus.unanswered));
    }
  }

  static final _random = Random.secure();
  static String _newId() => [
    for (var i = 0; i < 16; i++)
      _random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ].join();
}

/// A command on its way.
class SentCommand {
  SentCommand._(
    this._sender, {
    required this.id,
    required this.deviceId,
    required this.name,
    required this._arguments,
    required this._epoch,
    required this._deadline,
  });

  final CommandSender _sender;
  final String id;
  final String deviceId;
  final String name;
  final Map<String, dynamic> _arguments;
  final int? _epoch;
  final Duration _deadline;
  final _result = Completer<CommandResult>();
  Timer? _timer;

  Future<CommandResult> get result => _result.future;

  /// Stops repeating it because a newer one replaces it. Does not undo it.
  void supersede() => _finish(const CommandResult(CommandStatus.superseded));

  void _finish(CommandResult result) {
    if (_result.isCompleted) return;
    _timer?.cancel();
    _sender._waiting.remove(id);
    if (!result.isDone && result.status != CommandStatus.superseded) {
      _log.info(
        '$name on $deviceId: ${result.status.name}, '
        '${result.reason ?? 'no reason given'}',
      );
    }
    _result.complete(result);
  }
}
