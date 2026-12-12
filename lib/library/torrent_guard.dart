import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

final _log = Logger('sentorr.library.guard');

/// A torrent's files are being deleted, so they are not checked meanwhile.
class TorrentBeingDeleted implements Exception {
  const TorrentBeingDeleted(this.infoHash);
  final String infoHash;

  @override
  String toString() => 'This download is being deleted.';
}

final torrentGuardProvider = Provider<TorrentGuard>((ref) => TorrentGuard());

/// Keeps integrity checks and deletion of the same torrent apart, by info
/// hash: deleting waits for a check hashing those files, and a check
/// refuses a torrent while it is being deleted.
class TorrentGuard {
  final _checks = <String, Future<void>>{};
  final _deleting = <String, int>{};

  static String _key(String infoHash) => infoHash.toLowerCase();

  bool deleting(String infoHash) => _deleting.containsKey(_key(infoHash));

  /// Runs [check] on [infoHash]'s files, unless they are being deleted,
  /// when it throws [TorrentBeingDeleted].
  Future<T> check<T>(String infoHash, Future<T> Function() check) {
    final key = _key(infoHash);
    if (_deleting.containsKey(key)) {
      _log.info('Not checking $infoHash: it is being deleted');
      return Future.error(TorrentBeingDeleted(infoHash));
    }
    final run = check();
    final done = run.then<void>((_) {}, onError: (Object _) {});
    _checks[key] = done;
    done.whenComplete(() {
      if (identical(_checks[key], done)) _checks.remove(key);
    }).ignore();
    return run;
  }

  /// Runs [delete] once no check hashes [infoHash]'s files, refusing new
  /// checks until it is done.
  Future<T> delete<T>(String infoHash, Future<T> Function() delete) async {
    final key = _key(infoHash);
    _deleting[key] = (_deleting[key] ?? 0) + 1;
    try {
      if (_checks[key] case final running?) {
        _log.info('Deleting $infoHash once its integrity check finishes');
        await running;
      }
      return await delete();
    } finally {
      final left = _deleting[key]! - 1;
      if (left == 0) {
        _deleting.remove(key);
      } else {
        _deleting[key] = left;
      }
    }
  }
}
