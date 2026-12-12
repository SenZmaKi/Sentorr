import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart' show ThemeMode;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/settings/models.dart';
import 'package:sentorr/settings/repository.dart';
import 'package:sentorr/shared/persistence/credential_store.dart';
import 'package:sentorr/shared/persistence/json_file_store.dart';
import 'package:torrent_stream/torrent_stream.dart';

class _Keychain extends CredentialStore {
  ProxyCredentials? login;
  bool readFails = false;
  @override
  Future<ProxyCredentials?> readProxy() async {
    if (readFails) throw PlatformException(code: 'locked');
    return login;
  }

  @override
  Future<void> writeProxy(ProxyCredentials credentials) async =>
      login = credentials.username.isEmpty && credentials.password.isEmpty
      ? null
      : credentials;
}

class _FailingStore extends JsonFileStore {
  _FailingStore(super.file);
  bool fail = false;
  @override
  Future<void> write(Map<String, dynamic> value) => fail
      ? Future.error(const FileSystemException('disk full'))
      : super.write(value);
}

AppSettings _withProxy(String host, String username) => AppSettings(
  network: NetworkSettings(
    proxy: ProxySettings(
      kind: TorrentProxyKind.socks5,
      host: host,
      username: username,
      password: 'secret',
    ),
  ),
);

void main() {
  late Directory root;
  late File file;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('sentorr_settings_repo');
    file = File('${root.path}/settings.json');
  });
  tearDown(() => root.delete(recursive: true));

  test('a failed file save puts the previous proxy login back', () async {
    final keychain = _Keychain();
    final store = _FailingStore(file);
    final repository = SettingsRepository(store, credentials: keychain);
    await repository.save(_withProxy('old', 'alice'));
    store.fail = true;
    await expectLater(
      repository.save(_withProxy('new', 'bob')),
      throwsA(isA<FileSystemException>()),
    );
    expect(keychain.login?.username, 'alice');
    store.fail = false;
    final loaded = await SettingsRepository(
      JsonFileStore(file),
      credentials: keychain,
    ).load();
    expect(loaded.network.proxy.host, 'old');
    expect(loaded.network.proxy.username, 'alice');
  });

  test('an unreadable keychain still starts with the saved settings', () async {
    await JsonFileStore(file)
        .write(const AppSettings(themeMode: ThemeMode.dark).toJson());
    final keychain = _Keychain()..readFails = true;
    final loaded = await SettingsRepository(
      JsonFileStore(file),
      credentials: keychain,
    ).load();
    expect(loaded.themeMode, ThemeMode.dark);
    expect(loaded.network.proxy.username, isEmpty);
  });

  test('a login left in the file moves to the keychain and off disk', () async {
    final plain = JsonFileStore(file);
    await plain.write(_withProxy('host', 'alice').toJson());
    // A second save leaves the plaintext copy in the backup too.
    await plain.write(_withProxy('host', 'alice').toJson());
    final keychain = _Keychain();
    final loaded = await SettingsRepository(
      JsonFileStore(file),
      credentials: keychain,
    ).load();
    expect(loaded.network.proxy.username, 'alice');
    expect(keychain.login?.username, 'alice');
    expect(await file.readAsString(), isNot(contains('secret')));
    expect(
      await File('${file.path}.bak').readAsString(),
      isNot(contains('secret')),
    );
  });

  test('a non-integer resolution falls back instead of failing', () async {
    await file.writeAsString(
      jsonEncode({
        'themeMode': 'dark',
        'torrents': {'preferredResolution': 720.0},
      }),
    );
    final loaded = await SettingsRepository(JsonFileStore(file)).load();
    expect(loaded.themeMode, ThemeMode.dark);
    expect(loaded.torrents.preferredResolution, 1080);
  });

  test('an unknown proxy kind or interface keeps torrents offline', () {
    final settings = NetworkSettings.fromJson({
      'proxy': {'kind': 'tor', 'host': 'h'},
      'networkInterface': 5,
    });
    expect(settings.proxy.kind, TorrentProxyKind.none);
    expect(settings.proxy.unreadable, isTrue);
    expect(settings.interfaceUnreadable, isTrue);
    expect(settings.routeUnreadable, isTrue);
  });
}
