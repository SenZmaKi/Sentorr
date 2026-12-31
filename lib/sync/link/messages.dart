/// What travels over a link between two paired devices. The link itself
/// handles hello and pings; see docs/sync/ECOSYSTEM.md.
sealed class LinkMessage {
  const LinkMessage();

  Map<String, dynamic> toJson();

  /// Null for a type this build does not know, which is ignored so a newer
  /// device can say more. Throws [FormatException] for a malformed one.
  static LinkMessage? fromJson(Object? json) {
    if (json is! Map<String, dynamic>) {
      throw const FormatException('Invalid link message');
    }
    return switch (json) {
      {
        'type': 'live',
        'topic': final String topic,
        'sequence': final int sequence,
        'snapshot': final bool snapshot,
      }
          when sequence >= 0 =>
        LiveMessage(
          topic: topic,
          sequence: sequence,
          snapshot: snapshot,
          data: _object(json['data']),
        ),
      {'type': 'live-request', 'topic': final String topic} => LiveRequest(
        topic,
      ),
      {
        'type': 'command',
        'id': final String id,
        'name': final String name,
        'expiresMs': final int expires,
      }
          when id.isNotEmpty && id.length <= 128 && expires > 0 =>
        CommandMessage(
          id: id,
          name: name,
          arguments: _object(json['arguments']) ?? const {},
          epoch: _optionalInt(json['epoch']),
          expires: Duration(milliseconds: expires),
        ),
      {
        'type': 'result',
        'id': final String id,
        'outcome': final String outcome,
      } =>
        ResultMessage(
          id: id,
          // One this build does not know did not do what was asked.
          outcome:
              CommandOutcome.values
                  .where((o) => o.name == outcome)
                  .firstOrNull ??
              CommandOutcome.failed,
          reason: json['reason'] is String ? json['reason'] as String : null,
          data: _object(json['data']) ?? const {},
        ),
      {'type': 'live' || 'live-request' || 'command' || 'result'} =>
        throw FormatException('Invalid ${json['type']} message'),
      {'type': String _} => null,
      _ => throw const FormatException('Link message without a type'),
    };
  }
}

/// The owner's [topic] as it is now, or what changed since [sequence] - 1.
class LiveMessage extends LinkMessage {
  const LiveMessage({
    required this.topic,
    required this.sequence,
    required this.snapshot,
    required this.data,
  });

  final String topic;

  /// Counts up by one per message on this topic and link. A gap means one
  /// was missed, so the receiver asks for a snapshot.
  final int sequence;

  /// Whether [data] is everything. Otherwise its keys replace those held,
  /// and a null value removes its key.
  final bool snapshot;

  /// Null on a snapshot when the topic has nothing, e.g. nothing plays.
  final Map<String, dynamic>? data;

  @override
  Map<String, dynamic> toJson() => {
    'type': 'live',
    'topic': topic,
    'sequence': sequence,
    'snapshot': snapshot,
    'data': data,
  };
}

/// Asks for a snapshot of the other device's [topic].
class LiveRequest extends LinkMessage {
  const LiveRequest(this.topic);
  final String topic;

  @override
  Map<String, dynamic> toJson() => {'type': 'live-request', 'topic': topic};
}

/// Something for the other device to do.
class CommandMessage extends LinkMessage {
  const CommandMessage({
    required this.id,
    required this.name,
    required this.expires,
    this.arguments = const {},
    this.epoch,
  });

  /// Kept on a retry, so what it asks happens once.
  final String id;
  final String name;
  final Map<String, dynamic> arguments;

  /// The playback session's epoch this was meant for; null for commands that
  /// are not about playback.
  final int? epoch;

  /// How long after it arrives it is still worth doing.
  final Duration expires;

  @override
  Map<String, dynamic> toJson() => {
    'type': 'command',
    'id': id,
    'name': name,
    'arguments': arguments,
    'epoch': ?epoch,
    'expiresMs': expires.inMilliseconds,
  };
}

enum CommandOutcome {
  done,

  /// Understood and turned down, e.g. for an older epoch.
  refused,

  /// This build or device does not do that.
  unsupported,
  failed,
  expired,
}

class ResultMessage extends LinkMessage {
  const ResultMessage({
    required this.id,
    required this.outcome,
    this.reason,
    this.data = const {},
  });

  /// The command's.
  final String id;
  final CommandOutcome outcome;

  /// Shown to the viewer when it was not [CommandOutcome.done].
  final String? reason;
  final Map<String, dynamic> data;

  @override
  Map<String, dynamic> toJson() => {
    'type': 'result',
    'id': id,
    'outcome': outcome.name,
    'reason': ?reason,
    'data': data,
  };
}

Map<String, dynamic>? _object(Object? value) => switch (value) {
  null => null,
  final Map<String, dynamic> map => map,
  _ => throw const FormatException('Expected an object'),
};

int? _optionalInt(Object? value) => switch (value) {
  null => null,
  final int number => number,
  _ => throw const FormatException('Expected a whole number'),
};
