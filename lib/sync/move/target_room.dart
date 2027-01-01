import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../player/engine.dart';
import '../../player/session.dart';
import '../../player/stream/offline_source.dart';
import '../session/session_host.dart';
import 'commands.dart';

final _log = Logger('sentorr.sync.move');

/// Fails with a [MoveProblem] unless [source] can be read now. A second video
/// cannot be opened beside the one that plays, so this is all that is known
/// before that one is closed for it.
Future<void> checkReady(OfflineSource source) async {
  final ready = switch (source) {
    PeerFile(:final available?) => await available(),
    LocalFile(:final path) => File(path).existsSync(),
    _ => true,
  };
  if (!ready) {
    throw const MoveProblem('The video could not be reached from there.');
  }
}

/// Closes what plays here and waits until its player has gone.
Future<Displaced?> makeRoom(Ref ref) async {
  final session = ref.read(playerSessionProvider);
  if (session == null) return null;
  final controls = ref.read(sessionHostProvider).controls;
  final displaced = Displaced._(
    session,
    controls?.position.value,
    controls?.playing.value ?? false,
  );
  _log.info('Closing ${session.current ?? 'what plays here'} for a move');
  controls?.local?.engine.silence().ignore();
  ref.read(playerSessionProvider.notifier).close();
  for (var i = 0; i < 60 && ref.exists(playbackEngineProvider); i++) {
    // Its page leaves with an animation, which a hidden window does not draw.
    WidgetsBinding.instance.scheduleForcedFrame();
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
  return displaced;
}

/// What played here before something moved here.
class Displaced {
  Displaced._(this._session, this._position, this._playing);

  final PlayerSession _session;
  final Duration? _position;
  final bool _playing;

  /// Opens it again as it was, since nothing took its place.
  void restore(Ref ref) {
    if (ref.read(playerSessionProvider) != null) return;
    final id = _session.current?.id;
    _log.info('Going back to ${_session.current ?? 'what played here'}');
    ref
        .read(playerSessionProvider.notifier)
        .play(
          _session.request,
          queue: _session.queue,
          torrent: _session.torrents[id],
          options: _session.options[id],
          source: id == null ? null : _session.sourceFor(id),
          start: _position,
          autoplay: _playing,
        );
  }
}
