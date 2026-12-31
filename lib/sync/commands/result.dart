import '../link/link.dart';

enum CommandStatus {
  done,

  /// Understood and turned down, e.g. for an older epoch.
  refused,

  /// The other device does not do that.
  unsupported,
  failed,

  /// It arrived too late and was not done.
  expired,

  /// There was no link, so it was never sent.
  unreachable,

  /// Sent, but no answer came in time. It may have been done.
  unanswered,

  /// A newer one took its place before this was answered. It may have been
  /// done.
  superseded,
}

/// How a sent command went.
class CommandResult {
  const CommandResult(this.status, {this.reason, this.data = const {}});

  CommandResult.answer(ResultMessage message)
    : this(
        switch (message.outcome) {
          CommandOutcome.done => CommandStatus.done,
          CommandOutcome.refused => CommandStatus.refused,
          CommandOutcome.unsupported => CommandStatus.unsupported,
          CommandOutcome.failed => CommandStatus.failed,
          CommandOutcome.expired => CommandStatus.expired,
        },
        reason: message.reason,
        data: message.data,
      );

  final CommandStatus status;

  /// In words for the viewer, when it was not [CommandStatus.done].
  final String? reason;
  final Map<String, dynamic> data;

  bool get isDone => status == CommandStatus.done;
}
