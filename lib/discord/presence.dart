import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import 'ipc.dart';

final _log = Logger('sentorr.discord');

/// The Discord application Sentorr appears as. Its name is what Discord
/// shows after "Watching" where it shows no details.
const discordClientId = String.fromEnvironment('DISCORD_CLIENT_ID');

/// Discord runs its RPC socket only on desktop.
bool get discordPresenceSupported =>
    discordClientId.isNotEmpty &&
    !kIsWeb &&
    (Platform.isWindows || Platform.isMacOS || Platform.isLinux);

/// Keeps the profile's activity in step with the latest one asked for.
/// Discord allows 5 updates per 20 seconds, so bursts collapse into the
/// last one, and a missing Discord is retried while there is something to
/// show.
class DiscordPresence {
  DiscordPresence({
    required this.clientId,
    Future<DiscordIpc?> Function(String)? connect,
    this.minInterval = const Duration(seconds: 4),
    this.retryAfter = const Duration(seconds: 30),
  }) : _connect = connect ?? DiscordIpc.connect;

  final String clientId;
  final Future<DiscordIpc?> Function(String) _connect;
  final Duration minInterval, retryAfter;

  DiscordIpc? _ipc;
  String? _wanted, _shown;
  Timer? _timer;
  DateTime? _sentAt;
  bool _sending = false, _disposed = false;
  bool? _reachable;

  /// Shows [activity], or clears it when null.
  void show(Map<String, Object?>? activity) {
    final next = activity == null ? null : jsonEncode(activity);
    if (next == _wanted) return;
    _wanted = next;
    _schedule(Duration.zero);
  }

  void _schedule(Duration delay) {
    if (_disposed || _sending || (_timer?.isActive ?? false)) return;
    final since = _sentAt == null
        ? minInterval
        : DateTime.now().difference(_sentAt!);
    final wait = since < minInterval ? minInterval - since : Duration.zero;
    _timer = Timer(wait > delay ? wait : delay, () => unawaited(_flush()));
  }

  Future<void> _flush() async {
    _sending = true;
    var retry = false;
    try {
      final wanted = _wanted;
      // Nothing to clear when Discord was never reached.
      if (_ipc == null && wanted == null) {
        _shown = null;
        return;
      }
      final connected = _ipc != null;
      final ipc = _ipc ??= await _connect(clientId);
      if (!connected && (ipc != null) != _reachable) {
        _reachable = ipc != null;
        _log.info(
          ipc == null ? 'Discord not reachable, retrying' : 'Discord connected',
        );
      }
      if (_disposed) {
        _ipc = null;
        await ipc?.close();
        return;
      }
      if (ipc == null) {
        retry = true;
      } else {
        try {
          await ipc.setActivity(
            wanted == null
                ? null
                : (jsonDecode(wanted) as Map).cast<String, Object?>(),
          );
          _shown = wanted;
          _sentAt = DateTime.now();
        } catch (error) {
          _log.info('Discord activity not set', error);
          _ipc = null;
          unawaited(ipc.close());
          retry = true;
        }
      }
    } finally {
      _sending = false;
    }
    if (_wanted != _shown) _schedule(retry ? retryAfter : Duration.zero);
  }

  Future<void> dispose() async {
    _disposed = true;
    _timer?.cancel();
    final ipc = _ipc;
    _ipc = null;
    if (ipc == null) return;
    try {
      await ipc.setActivity(null).timeout(const Duration(seconds: 1));
    } catch (_) {}
    await ipc.close();
  }
}

final discordPresenceProvider = Provider<DiscordPresence>((ref) {
  final presence = DiscordPresence(clientId: discordClientId);
  ref.onDispose(() => unawaited(presence.dispose()));
  return presence;
});
