import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../player/playback_controls.dart';
import '../../player/queue_builder.dart';
import '../../player/stream/stream_status.dart';
import '../../shared/throttle.dart';
import '../commands/receiver.dart';
import '../link/link.dart';
import '../live/peer_topics.dart';
import '../live/publisher.dart';
import 'session_claim.dart';
import 'session_commands.dart';
import 'session_reader.dart';
import 'session_topic.dart';
import 'shared_session.dart';

final _log = Logger('sentorr.sync.session');

/// Read before `linkLayerProvider`, so commands find their handlers.
final sessionHostProvider = Provider<SessionHost>((ref) {
  final host = SessionHost(
    ref.read(linkHubProvider),
    ref.read(livePublisherProvider),
  );
  final stopAnswering = answerSessionCommands(
    ref.read(commandReceiverProvider),
    host,
  );
  // As they arrive, not through a provider of its own: those wait for a
  // frame, and an app in the background draws none.
  ref.listen(peerTopicsProvider, fireImmediately: true, (_, devices) {
    host.othersChanged([
      for (final topics in devices.values)
        if (topics[sessionTopic.name] case {
          'id': final String id,
          'epoch': final int epoch,
        })
          (id: id, epoch: epoch),
    ]);
  });
  ref.onDispose(() {
    stopAnswering();
    host.dispose();
  });
  return host;
});

typedef SessionKey = ({String id, int epoch});

/// Shares what plays in this app with linked devices for as long as its
/// player is open. Knows of a player only once it is [attach]ed, and leaves
/// it alone while no device is linked.
class SessionHost {
  SessionHost(this._hub, LivePublisher publisher)
    : _publication = publisher.publish(sessionTopic) {
    _links = _hub.opened.listen(_linkOpened);
    [..._hub.links.values].forEach(_linkOpened);
  }

  final LinkHub _hub;
  final LivePublication<SharedSession> _publication;
  late final StreamSubscription<PeerLink> _links;
  late final _throttle = Throttle(sessionTopic.interval, _publish);

  /// A fast download would otherwise send several times a second.
  late final _bufferedThrottle = Throttle(const Duration(seconds: 2), () {
    if (_reader?.bufferedChanged() != true) return false;
    _changed();
    return true;
  });

  PlaybackControls? _controls;

  /// Null while no device is linked.
  SessionReader? _reader;
  final _listened = <(Listenable, VoidCallback)>[];
  bool _scheduled = false;

  PlayRequest? _request;
  SessionClaim? _claim;
  final _moving = Expando<SessionClaim>();
  List<SessionKey> _others = const [];

  Duration get now => _hub.now;

  /// The player open here; null while there is none.
  PlaybackControls? get controls =>
      _controls?.session.value == null ? null : _controls;

  /// The session this device shows the picture of. Null when nothing plays,
  /// or once it has [movedAway].
  SessionKey? get current {
    final claim = _claimed();
    return claim == null || claim.stoodDown
        ? null
        : (id: claim.id, epoch: claim.epoch);
  }

  /// The session open here, also once it has [movedAway].
  SessionKey? get claim => switch (_claimed()) {
    final claim? => (id: claim.id, epoch: claim.epoch),
    null => null,
  };

  /// Another device has what is still open here, paused.
  bool get movedAway => _claimed()?.stoodDown ?? false;

  /// Shares [controls] until the returned function is called. That reads
  /// nothing from them, since what they show may be going too.
  VoidCallback attach(PlaybackControls controls) {
    _unfollow();
    _controls = controls;
    _follow();
    return () {
      if (_controls != controls) return;
      _unfollow();
      _controls = null;
      _publication.update(null);
    };
  }

  /// Makes [request]'s session one that moved here, rather than a new one.
  /// Call before opening the player on it, with an [epoch] one higher than
  /// where it came from.
  void openAs(PlayRequest request, {required String id, required int epoch}) {
    final claim = SessionClaim(id, epoch);
    if (identical(request, _request)) {
      _claim = claim;
      _yield();
      _changed();
    } else {
      _moving[request] = claim;
    }
  }

  SessionClaim? _claimed() {
    final request = _controls?.session.value?.request;
    if (request == null) return null;
    if (!identical(request, _request)) {
      _request = request;
      _claim = _moving[request] ?? SessionClaim.fresh();
      _moving[request] = null;
    }
    return _claim;
  }

  /// Everything other devices say they show.
  void othersChanged(List<SessionKey> others) {
    _others = others;
    _yield();
  }

  /// Stops here when another device has the same session after a later move.
  void _yield() {
    final mine = current, controls = _controls;
    if (mine == null || controls == null) return;
    final later = _others
        .where((o) => o.id == mine.id && o.epoch > mine.epoch)
        .firstOrNull;
    if (later == null) return;
    _log.info(
      'Pausing: playback moved to another device '
      '(epoch ${mine.epoch}, now ${later.epoch})',
    );
    final claim = _claim!..stoodDown = true;
    _publication.update(null);
    unawaited(
      controls.pause().then(
        (_) {
          claim.paused = true;
          _changed();
        },
        onError: (Object error, StackTrace stack) =>
            _log.warning('Could not pause what moved away', error, stack),
      ),
    );
  }

  /// Seeks, showing others the new position at once.
  Future<void> seek(Duration position) async {
    _reader?.seeking(position);
    _changed();
    try {
      await _controls?.seek(position);
    } catch (_) {
      _reader?.seekFailed();
      _changed();
      rethrow;
    }
  }

  void _linkOpened(PeerLink link) {
    if (!link.isOpen) return;
    _follow();
    unawaited(
      link.closed.then((_) {
        if (_hub.links.values.any((l) => l.isOpen)) return;
        _unfollow();
      }),
    );
  }

  void _follow() {
    final controls = _controls;
    if (controls == null ||
        _reader != null ||
        !_hub.links.values.any((l) => l.isOpen)) {
      return;
    }
    final reader = _reader = SessionReader(controls, () => _hub.now);
    _listen(controls.session, () {
      reader.sessionChanged();
      _yield();
      _changed();
    });
    var status = controls.status.value;
    _listen(controls.status, () {
      final before = status, now = status = controls.status.value;
      reader.statusChanged();
      // Download figures change all the time.
      if (now?.stage != before?.stage ||
          (now?.stage == StreamStage.failed &&
              now?.problem != before?.problem)) {
        _changed();
      }
    });
    _listen(controls.position, () {
      if (reader.moved()) _changed();
    });
    _listen(controls.buffered, () => _bufferedThrottle());
    for (final value in <Listenable>[
      controls.playing,
      controls.running,
      controls.buffering,
      controls.completed,
      controls.duration,
      controls.speed,
      controls.volume,
      // Asks the player every second, one more reason to need a link.
      controls.tracks,
      controls.captions,
      controls.delays,
    ]) {
      _listen(value, _changed);
    }
    // At once: a new link's first message says what plays.
    _publish();
  }

  void _listen(Listenable value, VoidCallback listener) {
    value.addListener(listener);
    _listened.add((value, listener));
  }

  void _unfollow() {
    for (final (value, listener) in _listened) {
      value.removeListener(listener);
    }
    _listened.clear();
    _reader = null;
    _throttle.cancel();
    _bufferedThrottle.cancel();
  }

  /// Several values often change together; they are read once all have.
  void _changed() {
    if (_scheduled) return;
    _scheduled = true;
    scheduleMicrotask(() {
      _scheduled = false;
      if (_reader != null) _throttle();
    });
  }

  bool _publish() {
    final reader = _reader;
    if (reader == null) return false;
    _yield();
    // Played on here after it left: that is another session, or the two
    // devices would keep pausing each other.
    if (_claimed() case final claim?
        when claim.stoodDown && claim.paused && _controls!.playing.value) {
      _log.info('Playing here again, apart from where it moved');
      _claim = SessionClaim.fresh();
    }
    final mine = current;
    _publication.update(
      mine == null ? null : reader.read(id: mine.id, epoch: mine.epoch),
    );
    return true;
  }

  void dispose() {
    unawaited(_links.cancel());
    _unfollow();
    _controls = null;
    _publication.close();
  }
}
