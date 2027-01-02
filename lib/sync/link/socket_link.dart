import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:logging/logging.dart';

import '../models.dart';
import 'clock_offset.dart';
import 'hello.dart';
import 'link.dart';

final _log = Logger('sentorr.sync.link');

/// Anything larger belongs in a request of its own, where it cannot hold up
/// a pause.
const maxLinkMessage = 1 << 20;

/// Why a link closed, as the other end is told.
abstract final class LinkClose {
  static const normal = 1000,
      leaving = 1001,
      mismatch = 4001,
      duplicate = 4002,
      unpaired = 4003,
      silent = 4004,
      hello = 4005;
}

/// A [PeerLink] over a WebSocket. It starts out unannounced: the hub reads
/// [greeting], answers with [greet] and then calls [open].
class SocketLink implements PeerLink {
  SocketLink(
    this._socket, {
    required this.device,
    required this.dialledHere,
    required this._now,
    required this._authorized,
  }) {
    // A write that fails also ends the stream below, which is where it is
    // handled.
    _socket.done.ignore();
    _greeting.future.ignore();
    _socket.listen(
      _onData,
      onError: (Object error) => _end('failed: $error'),
      onDone: () => _end(_remoteReason()),
    );
  }

  static const _pingEvery = Duration(seconds: 15);
  static const _answerWithin = Duration(seconds: 5);

  /// Enough round trips at the start for one to be quick.
  static const _firstSamples = 4;

  final WebSocket _socket;
  final PairedDevice device;
  final bool dialledHere;
  final Duration Function() _now;

  /// Whether [device] is still paired, asked again for every message.
  final bool Function() _authorized;

  final _messages = StreamController<LinkMessage>();
  final _greeting = Completer<LinkHello>();
  final _closed = Completer<void>();
  final _offset = ClockOffset();
  Completer<void>? _heard;
  Timer? _pings;
  void Function()? _onClosed;
  LinkHello? _hello;

  @override
  String get deviceId => device.id;

  /// The other device's hello; an error if the link closes without one.
  Future<LinkHello> get greeting => _greeting.future;

  /// [greeting], once it came.
  LinkHello get hello => _hello!;

  @override
  Set<LinkCapability> get capabilities => _hello?.capabilities ?? const {};

  // Asked at delivery too: a message may wait here while its sender is
  // unpaired.
  @override
  late final Stream<LinkMessage> messages = _messages.stream.where(
    (_) => _authorized(),
  );

  @override
  bool get isOpen => !_closed.isCompleted;
  @override
  Duration? get clockOffset => _offset.value;
  @override
  Future<void> get closed => _closed.future;

  void greet(LinkHello hello) => _write(hello.toJson());

  /// Starts pings, and calls [onClosed] the moment the link is no longer
  /// open.
  void open(void Function() onClosed) {
    _onClosed = onClosed;
    _pings = Timer.periodic(_pingEvery, (_) => unawaited(check()));
    unawaited(check());
  }

  @override
  void send(LinkMessage message) => _write(message.toJson());

  void _write(Map<String, dynamic> json) {
    if (!isOpen) return;
    final bytes = utf8.encode(jsonEncode(json));
    if (bytes.length > maxLinkMessage) {
      // Sent, it would cost the whole link.
      _log.warning(
        'Dropped a ${bytes.length >> 10} KiB ${json['type']} message to '
        '${device.name}: too large',
      );
      return;
    }
    try {
      _socket.addUtf8Text(bytes);
    } on StateError {
      // It broke a moment ago, and its stream is about to end and say so.
      _log.fine('Could not write to ${device.name}: the link just broke');
    }
  }

  @override
  Future<bool> check({Duration within = _answerWithin}) async {
    if (!isOpen) return false;
    final heard = _heard ??= Completer<void>();
    _write({'type': 'ping', 'at': _now().inMicroseconds});
    try {
      await heard.future.timeout(within);
    } on TimeoutException {
      await close(
        code: LinkClose.silent,
        reason: 'No answer in ${within.inMilliseconds} ms',
      );
    }
    return isOpen;
  }

  void _onData(Object? data) {
    if (!isOpen) return;
    _heard?.complete();
    _heard = null;
    if (!_authorized()) {
      unawaited(close(code: LinkClose.unpaired, reason: 'No longer paired'));
      return;
    }
    try {
      if (data is! String) throw const FormatException('Not text');
      final json = jsonDecode(data);
      if (_hello == null) return _onHello(json);
      _onMessage(json);
    } catch (error) {
      // Not the message itself: it can say what is being watched.
      final what = error is FormatException ? error.message : error.runtimeType;
      if (_hello == null) {
        unawaited(close(code: LinkClose.hello, reason: 'Invalid hello'));
      }
      _log.info('Ignored a malformed message from ${device.name}: $what');
    }
  }

  void _onHello(Object? json) {
    final LinkHello hello;
    try {
      hello = LinkHello.fromJson(json);
    } on LinkMismatch catch (mismatch) {
      unawaited(close(code: LinkClose.mismatch, reason: '$mismatch'));
      return;
    }
    if (hello.deviceId != device.id) {
      unawaited(
        close(code: LinkClose.hello, reason: 'Hello from another device'),
      );
      return;
    }
    _hello = hello;
    _greeting.complete(hello);
  }

  void _onMessage(Object? json) {
    switch (json) {
      case {'type': 'ping', 'at': final int at}:
        _write({'type': 'pong', 'at': at, 'now': _now().inMicroseconds});
      case {'type': 'pong', 'at': final int at, 'now': final int there}:
        _offset.add(
          sent: Duration(microseconds: at),
          received: _now(),
          there: Duration(microseconds: there),
        );
        if (_offset.samples < _firstSamples) unawaited(check());
      case {'type': 'ping' || 'pong'}:
        throw const FormatException('Invalid ping');
      default:
        final message = LinkMessage.fromJson(json);
        if (message == null) {
          _log.fine('Ignored an unknown message from ${device.name}');
        } else {
          _messages.add(message);
        }
    }
  }

  @override
  Future<void> close({
    int code = LinkClose.normal,
    String reason = 'Closed here',
  }) async {
    if (!isOpen) return;
    _end(reason);
    // Waits for the other end's goodbye, which a dead one never says.
    _socket.close(code, reason).ignore();
  }

  void _end(String reason) {
    if (!isOpen) return;
    _closed.complete();
    _pings?.cancel();
    _heard?.complete();
    _heard = null;
    if (!_greeting.isCompleted) _greeting.completeError(LinkRefused(reason));
    unawaited(_messages.close());
    if (_onClosed case final onClosed?) {
      _log.info('Link with ${device.name} closed: $reason');
      onClosed();
    }
  }

  /// The WebSocket does not say why it gave up on a broken or oversized
  /// message, only that it did.
  String _remoteReason() => switch ((_socket.closeCode, _socket.closeReason)) {
    (_, final String reason) when reason.isNotEmpty => 'by it: $reason',
    (WebSocketStatus.protocolError, _) =>
      'broken frame or message over ${maxLinkMessage >> 10} KiB',
    (final int code, _)
        when code != WebSocketStatus.abnormalClosure &&
            code != WebSocketStatus.noStatusReceived =>
      'by it, code $code',
    _ => 'connection lost',
  };
}

/// A connection that ended before it became a link.
class LinkRefused implements Exception {
  const LinkRefused(this.reason);
  final String reason;

  @override
  String toString() => reason;
}
