import 'link.dart';

/// Raised when what travels over a link changes shape. Another number at the
/// other end closes the link.
const linkProtocol = 2;

/// The first message each way. The device with the smaller id sends its own
/// only once it has the other's and wants the connection, so one of the two
/// decides which connection stays and its hello is the answer.
class LinkHello {
  const LinkHello({
    required this.deviceId,
    required this.capabilities,
    required this.run,
    required this.turn,
  });

  final String deviceId;
  final Set<LinkCapability> capabilities;

  /// Names this launch of the sender. Within one, a higher [turn] is the
  /// later choice: hellos on two connections can arrive in either order.
  final String run;
  final int turn;

  bool isBefore(LinkHello other) => run == other.run && turn < other.turn;

  Map<String, dynamic> toJson() => {
    'type': 'hello',
    'protocol': linkProtocol,
    'device': deviceId,
    'capabilities': [for (final c in capabilities) c.name],
    'run': run,
    'turn': turn,
  };

  /// Throws [LinkMismatch] for another protocol, whose hello may say
  /// anything else, and [FormatException] for one that is malformed.
  factory LinkHello.fromJson(Object? json) {
    if (json case {'type': 'hello', 'protocol': final int protocol}
        when protocol != linkProtocol) {
      throw LinkMismatch(protocol);
    }
    if (json case {
      'type': 'hello',
      'protocol': int _,
      'device': final String device,
      'capabilities': final List<dynamic> capabilities,
      'run': final String run,
      'turn': final int turn,
    }) {
      return LinkHello(
        deviceId: device,
        // Ones this build does not know are nothing it could use.
        capabilities: {
          for (final c in LinkCapability.values)
            if (capabilities.contains(c.name)) c,
        },
        run: run,
        turn: turn,
      );
    }
    throw const FormatException('Invalid hello');
  }
}

class LinkMismatch implements Exception {
  const LinkMismatch(this.theirs);
  final int theirs;

  @override
  String toString() =>
      'Link protocol $theirs there, $linkProtocol here; update both';
}
