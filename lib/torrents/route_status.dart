import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../settings/network_settings.dart';
import '../settings/notifier.dart';
import 'network_interfaces.dart';

final _log = Logger('sentorr.torrents.route');

/// Whether something answers at a proxy's address.
typedef ProxyCheck = Future<bool> Function(String host, int port);

final proxyCheckProvider = Provider<ProxyCheck>((_) => proxyAnswers);

Future<bool> proxyAnswers(String host, int port) async {
  try {
    final socket = await Socket.connect(
      host,
      port,
      timeout: const Duration(seconds: 5),
    );
    socket.destroy();
    return true;
  } on Object catch (error) {
    _log.info('No proxy answered at $host:$port: $error');
    return false;
  }
}

/// Why the VPN interface or proxy chosen in settings keeps every torrent
/// from connecting, or null while nothing does. Checked again and again
/// while something shows it, as VPNs come and go.
final torrentRouteProblemProvider =
    NotifierProvider.autoDispose<TorrentRouteProblem, String?>(
      TorrentRouteProblem.new,
    );

class TorrentRouteProblem extends Notifier<String?> {
  static const _interval = Duration(seconds: 10);
  Timer? _timer;

  /// Rises with each build and pause, so a late answer is dropped.
  int _run = 0;

  @override
  String? build() {
    final (interface, proxy) = ref.watch(
      settingsProvider.select(
        (s) => (_interface(s.network), _proxy(s.network)),
      ),
    );
    _stop();
    ref.onDispose(_stop);
    if (interface == null && proxy == null) return null;
    ref.onCancel(_stop);
    ref.onResume(() => _start(interface, proxy));
    _start(interface, proxy);
    return null;
  }

  static String? _interface(NetworkSettings n) => n.networkInterface;

  /// A record, as [ProxySettings] has no equality.
  static ({bool unreadable, String host, int port})? _proxy(
    NetworkSettings n,
  ) => n.proxy.enabled || n.proxy.unreadable
      ? (unreadable: n.proxy.unreadable, host: n.proxy.host, port: n.proxy.port)
      : null;

  void _stop() {
    _run++;
    _timer?.cancel();
    _timer = null;
  }

  void _start(
    String? interface,
    ({bool unreadable, String host, int port})? proxy,
  ) {
    _stop();
    final run = _run;
    var checking = false;
    Future<void> check() async {
      if (checking) return;
      checking = true;
      final problem = await _problem(interface, proxy);
      checking = false;
      if (run != _run || !ref.mounted || problem == state) return;
      _log.info(problem ?? 'Torrents can connect again');
      state = problem;
    }

    unawaited(check());
    _timer = Timer.periodic(_interval, (_) => unawaited(check()));
  }

  Future<String?> _problem(
    String? interface,
    ({bool unreadable, String host, int port})? proxy,
  ) async {
    if (interface == NetworkSettings.unreadableInterface) {
      return 'Torrents are paused because the saved VPN interface could not '
          'be read. Choose it again.';
    }
    if (proxy != null && proxy.unreadable) {
      return 'Torrents are paused because the saved proxy could not be read. '
          'Choose it again.';
    }
    if (interface != null) {
      try {
        final devices = await ref.read(networkDeviceListProvider)();
        if (!devices.any((d) => d.name == interface)) {
          return 'Torrents are paused because $interface is down. Reconnect '
              'your VPN or choose another interface.';
        }
      } on Object catch (error) {
        _log.warning('Could not list network interfaces: $error');
      }
    }
    if (proxy == null || !ref.mounted) return null;
    if (proxy.host.isEmpty) {
      return 'Torrents are paused because the proxy has no address.';
    }
    if (await ref.read(proxyCheckProvider)(proxy.host, proxy.port)) return null;
    return 'Torrents are paused because the proxy at '
        '${proxy.host}:${proxy.port} is not answering.';
  }
}
