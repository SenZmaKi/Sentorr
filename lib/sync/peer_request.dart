import 'dart:async';
import 'dart:io';

/// A request another device refused or could not answer.
class PeerException implements Exception {
  const PeerException(this.message, {this.status});
  final String message;
  final int? status;

  @override
  String toString() => message;
}

/// Owns one cancellable media operation, without closing other peer traffic.
class PeerRequest {
  final _cancelled = Completer<void>();
  final _clients = <HttpClient>{};
  final _release = <HttpClient, void Function(bool)>{};
  bool get isCancelled => _cancelled.isCompleted;
  void bind(HttpClient client, {void Function(bool)? release}) {
    _clients.add(client);
    if (release != null) _release[client] = release;
    if (isCancelled) client.close(force: true);
  }

  void cancel() {
    if (!isCancelled) _cancelled.complete();
    for (final client in _clients) {
      client.close(force: true);
      _release.remove(client)?.call(false);
    }
    _clients.clear();
  }

  /// Return a fully consumed media connection to its per-peer idle pool.
  void complete() {
    for (final client in _clients) {
      final release = _release.remove(client);
      if (release != null) {
        release(true);
      } else {
        client.close();
      }
    }
    _clients.clear();
  }

  Future<T> wait<T>(Future<T> operation) => Future.any([
    operation,
    _cancelled.future.then<T>(
      (_) => throw const PeerException('Request cancelled'),
    ),
  ]);
}
