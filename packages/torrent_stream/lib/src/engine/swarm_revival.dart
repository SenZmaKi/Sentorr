import 'package:libtorrent_dart/libtorrent_dart.dart';

/// Gets a torrent back to seeders libtorrent has given up on.
///
/// Until something of a torrent is wanted it counts as finished, so seeders
/// reached that early hang up, and libtorrent offers a finished torrent no
/// seeders. It looks again only when connecting to someone else, so where
/// everyone it knows is a seeder, it would sit idle until a tracker's next
/// answer, a minute or more, with those seeders ready to send.
class SwarmRevival {
  SwarmRevival({Duration Function()? clock}) : _elapsed = clock ?? _stopwatch();
  final Duration Function() _elapsed;

  /// Doubles each time in a row, sparing trackers a swarm that is just gone.
  static const firstPause = Duration(seconds: 30);
  static const longestPause = Duration(minutes: 8);

  Duration? _next;
  Duration _pause = firstPause;

  static Duration Function() _stopwatch() {
    final watch = Stopwatch()..start();
    return () => watch.elapsed;
  }

  /// libtorrent's torrent_handle::ignore_min_interval.
  static const _ignoreMinInterval = 1;

  /// Whether a torrent in [status] is downloading, knows peers, but has none
  /// connected and none it would connect to; true at most once per pause.
  bool due(TorrentStatus status) => stranded(
    downloading: status.state == 3,
    peers: status.numPeers,
    connections: status.numConnections,
    candidates: status.connectCandidates,
    known: status.listPeers,
  );

  bool stranded({
    required bool downloading,
    required int peers,
    required int connections,
    required int candidates,
    required int known,
  }) {
    if (peers > 0) {
      _pause = firstPause;
      return false;
    }
    if (!downloading || connections > 0 || candidates > 0 || known == 0) {
      return false;
    }
    final now = _elapsed();
    if (_next case final next? when now < next) return false;
    _next = now + _pause;
    if (_pause < longestPause) _pause *= 2;
    return true;
  }

  /// Forgets what libtorrent believes of the swarm and asks for it afresh.
  void revive(TorrentHandle handle) {
    handle.clearPeers();
    handle.forceReannounceWithFlags(flags: _ignoreMinInterval);
    handle.forceDhtAnnounce();
  }
}
