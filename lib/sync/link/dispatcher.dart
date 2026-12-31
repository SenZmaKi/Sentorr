import 'dart:async';

import 'package:logging/logging.dart';

import 'link.dart';

final _log = Logger('sentorr.sync.link');

/// Something that talks over every link. It never hears from a link after
/// [linkClosed], nor from two links to one device at once.
abstract interface class LinkHandler {
  void linkOpened(PeerLink link);
  void linkMessage(PeerLink link, LinkMessage message);
  void linkClosed(PeerLink link);
}

/// The one listener of each link's messages, which can have only one, for
/// everything built on links.
class LinkDispatcher {
  LinkDispatcher(this._hub, this._handlers);

  final LinkHub _hub;
  final List<LinkHandler> _handlers;
  final _attached =
      <String, ({PeerLink link, StreamSubscription<LinkMessage> messages})>{};
  StreamSubscription<PeerLink>? _opened;

  void start() {
    if (_opened != null) return;
    _opened = _hub.opened.listen(_attach);
    [..._hub.links.values].forEach(_attach);
  }

  void _attach(PeerLink link) {
    final old = _attached[link.deviceId]?.link;
    if (!link.isOpen || old == link) return;
    // Its close may be reported only after the replacement opens.
    if (old != null) _detach(old);
    _attached[link.deviceId] = (
      link: link,
      messages: link.messages.listen(
        (message) {
          for (final handler in _handlers) {
            handler.linkMessage(link, message);
          }
        },
        onError: (Object error) =>
            _log.info('Message from ${link.deviceId} not read: $error'),
        onDone: () => _detach(link),
      ),
    );
    unawaited(link.closed.then((_) => _detach(link)));
    for (final handler in _handlers) {
      handler.linkOpened(link);
    }
  }

  void _detach(PeerLink link) {
    final attached = _attached[link.deviceId];
    if (attached == null || attached.link != link) return;
    _attached.remove(link.deviceId);
    unawaited(attached.messages.cancel());
    for (final handler in _handlers) {
      handler.linkClosed(link);
    }
  }

  void dispose() {
    unawaited(_opened?.cancel());
    for (final attached in _attached.values) {
      unawaited(attached.messages.cancel());
    }
    _attached.clear();
  }
}
