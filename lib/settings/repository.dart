import 'package:logging/logging.dart';

import '../shared/persistence/credential_store.dart';
import '../shared/persistence/json_file_store.dart';
import 'models.dart';

final _log = Logger('sentorr.settings');

class SettingsRepository {
  /// Without [credentials], as in debug builds and tests, proxy credentials
  /// stay in the settings file.
  SettingsRepository(this.store, {this.credentials});
  final JsonFileStore store;
  final CredentialStore? credentials;
  // Nothing stored reads as an empty login, so saving defaults (a fresh
  // install) never touches the keychain, which ad-hoc signed macOS builds
  // cannot use (errSecMissingEntitlement).
  ProxyCredentials _savedCredentials = (username: '', password: '');

  Future<AppSettings> load() async {
    final json = await store.read();
    if (json == null) {
      _log.info('No saved settings; writing defaults');
      const defaults = AppSettings();
      await save(defaults);
      return defaults;
    }
    final settings = await _parse(json);
    if (settings == null) return const AppSettings();
    final saved = await _readCredentials();
    if (saved == null) {
      await _moveCredentialsToKeychain(settings);
      return settings;
    }
    _savedCredentials = saved;
    final network = settings.network;
    return settings.copyWith(
      network: network.copyWith(
        proxy: network.proxy.copyWith(
          username: saved.username,
          password: saved.password,
        ),
      ),
    );
  }

  /// Null when [json] does not make settings; the file is kept aside so the
  /// next save cannot destroy what the viewer had.
  Future<AppSettings?> _parse(Map<String, dynamic> json) async {
    try {
      return AppSettings.fromJson(json);
    } catch (error, stack) {
      final aside =
          '${store.file.path}.${DateTime.now().microsecondsSinceEpoch}.corrupt';
      _log.warning(
        'Unreadable settings, kept as $aside; using defaults',
        error,
        stack,
      );
      try {
        await store.file.copy(aside);
      } catch (error, stack) {
        _log.warning('Could not keep unreadable settings', error, stack);
      }
      return null;
    }
  }

  /// A keychain that cannot be read, or whose corrupt entry cannot be
  /// deleted, must not stop the app starting: the proxy login reads empty.
  Future<ProxyCredentials?> _readCredentials() async {
    try {
      return await credentials?.readProxy();
    } catch (error, stack) {
      _log.warning('Proxy login unavailable; using none', error, stack);
      return null;
    }
  }

  /// A login saved in the file before the keychain held it moves there now,
  /// and a second write replaces the backup that still had it.
  Future<void> _moveCredentialsToKeychain(AppSettings settings) async {
    final proxy = settings.network.proxy;
    if (credentials == null ||
        (proxy.username.isEmpty && proxy.password.isEmpty)) {
      return;
    }
    try {
      await save(settings);
      await save(settings);
      _log.info('Moved the proxy login to the keychain');
    } catch (error, stack) {
      _log.warning(
        'Could not move the proxy login to the keychain',
        error,
        stack,
      );
    }
  }

  Future<void> save(AppSettings settings) async {
    final credentials = this.credentials;
    if (credentials == null) return store.write(settings.toJson());
    final network = settings.network;
    final proxy = network.proxy;
    final login = (username: proxy.username, password: proxy.password);
    final previous = _savedCredentials;
    if (login != previous) await credentials.writeProxy(login);
    final withoutLogin = proxy.copyWith(username: '', password: '');
    try {
      await store.write(
        settings
            .copyWith(network: network.copyWith(proxy: withoutLogin))
            .toJson(),
      );
    } catch (_) {
      // Otherwise a restart pairs the old proxy in the file with the new
      // login in the keychain.
      if (login != previous) await _restoreCredentials(credentials, previous);
      rethrow;
    }
    _savedCredentials = login;
  }

  Future<void> _restoreCredentials(
    CredentialStore credentials,
    ProxyCredentials previous,
  ) async {
    try {
      await credentials.writeProxy(previous);
    } catch (error, stack) {
      _log.warning('Could not restore the previous proxy login', error, stack);
    }
  }
}
