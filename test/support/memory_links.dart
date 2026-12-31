import 'dart:async';
import 'dart:convert';

import 'package:sentorr/sync/link/link.dart';

/// A hub without a network; connect two with [connectHubs].
class MemoryHub implements LinkHub {
  MemoryHub(
    this.deviceId, {
    this.capabilities = const {...LinkCapability.values},
  });

  final String deviceId;
  final Set<LinkCapability> capabilities;
  final _opened = StreamController<PeerLink>.broadcast(sync: true);

  @override
  final links = <String, PeerLink>{};

  @override
  Stream<PeerLink> get opened => _opened.stream;

  @override
  Duration now = Duration.zero;

  void _add(MemoryLink link) {
    links[link.deviceId] = link;
    _opened.add(link);
  }
}

/// Both ends of a new link between [a] and [b], as each sees the other.
(MemoryLink, MemoryLink) connectHubs(MemoryHub a, MemoryHub b) {
  final toB = MemoryLink._(a, b.deviceId, b.capabilities);
  final toA = MemoryLink._(b, a.deviceId, a.capabilities);
  toB._other = toA;
  toA._other = toB;
  a._add(toB);
  b._add(toA);
  return (toB, toA);
}

class MemoryLink implements PeerLink {
  MemoryLink._(this._hub, this.deviceId, this.capabilities);

  final MemoryHub _hub;
  late final MemoryLink _other;
  final _messages = StreamController<LinkMessage>();
  final _closed = Completer<void>();

  /// Everything sent from this end, including what [drop] lost.
  final sent = <LinkMessage>[];

  /// Loses the messages it returns true for, as a bad network would.
  bool Function(LinkMessage message) drop = (_) => false;

  @override
  final String deviceId;
  @override
  final Set<LinkCapability> capabilities;
  @override
  Duration? clockOffset = Duration.zero;

  @override
  Stream<LinkMessage> get messages => _messages.stream;
  @override
  Future<bool> check({Duration within = Duration.zero}) async => isOpen;
  @override
  bool get isOpen => !_closed.isCompleted;
  @override
  Future<void> get closed => _closed.future;

  @override
  void send(LinkMessage message) {
    if (!isOpen) return;
    sent.add(message);
    if (drop(message)) return;
    // Through JSON, so a test catches what would not survive the wire.
    final received = LinkMessage.fromJson(
      jsonDecode(jsonEncode(message.toJson())),
    );
    if (received != null) _other._messages.add(received);
  }

  @override
  Future<void> close() async {
    if (!isOpen) return;
    _closed.complete();
    if (_hub.links[deviceId] == this) _hub.links.remove(deviceId);
    unawaited(_messages.close());
    await _other.close();
  }
}
