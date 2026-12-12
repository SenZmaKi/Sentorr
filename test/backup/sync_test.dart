import 'dart:async';

import 'package:flutter/widgets.dart';

import 'dart:math';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/app/services.dart';
import 'package:sentorr/backup/backup_bundle.dart';
import 'package:sentorr/backup/drive/drive_auth.dart';
import 'package:sentorr/backup/notifier.dart';
import 'package:sentorr/backup/remote.dart';
import 'package:sentorr/backup/watch_backup.dart';
import 'package:sentorr/following/snapshot.dart';
import 'package:sentorr/following/models.dart';
import 'package:sentorr/following/notifier.dart';
import 'package:sentorr/settings/models.dart';
import 'package:sentorr/watching/models.dart';
import 'package:sentorr/watching/notifier.dart';

import '../support/fake_following.dart';
import '../support/fake_history.dart';
import '../support/fake_imdb.dart';
import '../support/fake_lists.dart';

import 'package:sentorr/lists/models.dart';
import 'package:sentorr/lists/notifier.dart';

/// One shared file, versioned like Drive's checksum.
class _Remote implements BackupRemote {
  String? _content;
  int revision = 0;
  int uploads = 0;
  bool needsPublication = false;
  Future<void> Function()? afterUpload;

  /// Runs once after the next download, as if another device synced then.
  Future<void> Function()? afterDownload;

  @override
  Future<RemoteBackup?> download() async {
    final content = _content;
    final result = content == null
        ? null
        : RemoteBackup(
            BackupBundle.decode(content),
            '$revision',
            needsPublication: needsPublication,
          );
    final hook = afterDownload;
    afterDownload = null;
    await hook?.call();
    return result;
  }

  @override
  Future<void> upload(BackupBundle bundle, {required String? basedOn}) async {
    if ((_content == null ? null : '$revision') != basedOn) {
      throw const BackupConflict();
    }
    _content = bundle.encode();
    revision++;
    uploads++;
    needsPublication = false;
    final hook = afterUpload;
    afterUpload = null;
    await hook?.call();
  }
}

class _SignedIn extends DriveAuth {
  _SignedIn() : super(dio: Dio(), openBrowser: (_) async => true);

  @override
  bool get connected => true;
}

final _now = DateTime.now();

WatchEntry _watched(int n, Duration ago) => WatchEntry(
  title: fakeTitle(n),
  position: const Duration(minutes: 10),
  duration: const Duration(minutes: 90),
  updatedAt: _now.subtract(ago),
);

/// An app with the given history and preferences, signed in to [remote].
ProviderContainer _device(
  _Remote remote, {
  List<WatchEntry> history = const [],
  List<FollowedSeries> followed = const [],
}) {
  final container = ProviderContainer(
    overrides: [
      ...watchHistoryOverrides(history),
      ...watchListsOverrides(),
      ...followedSeriesOverrides(followed),
      initialSettingsProvider.overrideWithValue(const AppSettings()),
      backupRemoteProvider.overrideWithValue(remote),
      driveAuthProvider.overrideWithValue(_SignedIn()),
    ],
  );
  addTearDown(container.dispose);
  container.read(backupProvider.notifier);
  return container;
}

Future<void> _sync(ProviderContainer device) =>
    device.read(backupProvider.notifier).syncNow();

List<String> _ids(ProviderContainer d) => [
  for (final e in d.read(watchHistoryProvider)) e.id,
];

class _MutableAuth extends DriveAuth {
  _MutableAuth() : super(dio: Dio(), openBrowser: (_) async => false);
  bool signedIn = true;
  int connections = 0;
  @override
  Future<void> connect() async {
    connections++;
    signedIn = true;
  }

  @override
  bool get connected => signedIn;
  @override
  Future<void> disconnect() async {
    signedIn = false;
  }
}

class _FailingSignOut extends _MutableAuth {
  @override
  Future<void> disconnect() async {
    signedIn = false;
    throw StateError('keychain unavailable');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'reconnect authenticates while an obsolete sync is still draining',
    () async {
      final remote = _Remote();
      final auth = _MutableAuth();
      final device = ProviderContainer(
        overrides: [
          ...watchHistoryOverrides(),
          ...watchListsOverrides(),
          ...followedSeriesOverrides(),
          initialSettingsProvider.overrideWithValue(const AppSettings()),
          backupRemoteProvider.overrideWithValue(remote),
          driveAuthProvider.overrideWithValue(auth),
        ],
      );
      addTearDown(device.dispose);
      final notifier = device.read(backupProvider.notifier);
      final entered = Completer<void>(), release = Completer<void>();
      remote.afterDownload = () async {
        entered.complete();
        await release.future;
      };
      final oldSync = notifier.syncNow();
      await entered.future;
      await notifier.disconnect();
      final reconnect = notifier.connect();
      // The auth callback runs before the old network request finishes.
      expect(auth.connections, 1);
      release.complete();
      await Future.wait([oldSync, reconnect]);
      expect(device.read(backupProvider).connected, isTrue);
      expect(device.read(backupProvider).busy, isFalse);
      expect(device.read(backupProvider).lastBackup, isNotNull);
      expect(remote.uploads, 1);
    },
  );

  test('a failing sign-out still leaves the viewer disconnected', () async {
    final auth = _FailingSignOut();
    final device = ProviderContainer(
      overrides: [
        ...watchHistoryOverrides(),
        ...watchListsOverrides(),
        ...followedSeriesOverrides(),
        initialSettingsProvider.overrideWithValue(const AppSettings()),
        backupRemoteProvider.overrideWithValue(_Remote()),
        driveAuthProvider.overrideWithValue(auth),
      ],
    );
    addTearDown(device.dispose);
    final notifier = device.read(backupProvider.notifier);
    await notifier.connect();
    expect(device.read(backupProvider).connected, isTrue);
    await notifier.disconnect();
    expect(device.read(backupProvider).connected, isFalse);
  });

  test('pending sync cannot merge or upload after disconnect', () async {
    final remote = _Remote()
      .._content = BackupBundle(
        watch: WatchSnapshot([_watched(9, Duration.zero)], {}),
        following: const FollowedSnapshot([], {}),
      ).encode()
      ..needsPublication = true;
    final auth = _MutableAuth();
    final device = ProviderContainer(
      overrides: [
        ...watchHistoryOverrides(),
        ...watchListsOverrides(),
        ...followedSeriesOverrides(),
        initialSettingsProvider.overrideWithValue(const AppSettings()),
        backupRemoteProvider.overrideWithValue(remote),
        driveAuthProvider.overrideWithValue(auth),
      ],
    );
    addTearDown(device.dispose);
    final notifier = device.read(backupProvider.notifier);
    final entered = Completer<void>(), release = Completer<void>();
    remote.afterDownload = () async {
      entered.complete();
      await release.future;
    };
    final pending = notifier.syncNow();
    await entered.future;
    await notifier.disconnect();
    expect(device.read(backupProvider).connected, false);
    expect(device.read(watchHistoryProvider), isEmpty);
    release.complete();
    await pending;
    expect(device.read(watchHistoryProvider), isEmpty);
    expect(remote.uploads, 0);
    expect(device.read(backupProvider).lastBackup, isNull);
  });

  test(
    'unchanged migrated snapshots are published once into the shared backup',
    () async {
      final remote = _Remote()
        .._content = BackupBundle(
          watch: const WatchSnapshot([], {}),
          following: const FollowedSnapshot([], {}),
        ).encode()
        ..needsPublication = true;
      final device = _device(remote);
      await _sync(device);
      expect(remote.uploads, 1);
      await _sync(device);
      expect(remote.uploads, 1);
    },
  );

  test(
    'changes and a sync request during upload run once more afterwards',
    () async {
      final remote = _Remote();
      final device = _device(remote);
      final entered = Completer<void>(), release = Completer<void>();
      remote.afterUpload = () async {
        entered.complete();
        await release.future;
      };
      final first = _sync(device);
      await entered.future;
      await device
          .read(watchHistoryProvider.notifier)
          .record(
            _watched(1, Duration.zero).item,
            position: const Duration(minutes: 20),
            duration: const Duration(minutes: 90),
          );
      final queued = _sync(device);
      release.complete();
      await Future.wait([first, queued]);
      expect(remote.uploads, 2);
      expect((await remote.download())!.bundle.watch.entries.single.id, 'tt1');
      expect(device.read(backupProvider).busy, false);
    },
  );

  testWidgets('backgrounding pushes dirty playback despite a recent backup', (
    tester,
  ) async {
    final remote = _Remote();
    final device = _device(remote);
    await _sync(device);
    final initialUploads = remote.uploads;
    await device
        .read(watchHistoryProvider.notifier)
        .record(
          _watched(1, Duration.zero).item,
          position: const Duration(minutes: 20),
          duration: const Duration(minutes: 90),
        );
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    await tester.pump();
    await tester.pump();
    expect(remote.uploads, initialUploads + 1);
    expect((await remote.download())!.bundle.watch.entries.single.id, 'tt1');
    device.dispose();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  });

  testWidgets('foreground PC publishes progress before phone resumes', (
    tester,
  ) async {
    final remote = _Remote();
    final pc = _device(remote), phone = _device(remote);
    await _sync(pc);
    await _sync(phone);
    final uploads = remote.uploads;
    Future<void> record(int minutes) => pc
        .read(watchHistoryProvider.notifier)
        .record(
          _watched(1, Duration.zero).item,
          position: Duration(minutes: minutes),
          duration: const Duration(minutes: 90),
        );
    await record(20);
    await tester.pump(const Duration(seconds: 59));
    expect(remote.uploads, uploads);
    // Continuous playback must not keep postponing publication.
    await record(21);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(remote.uploads, uploads + 1);
    await record(22);
    await tester.pump(const Duration(seconds: 5));
    expect(remote.uploads, uploads + 1);
    await tester.pump(const Duration(seconds: 55));
    await tester.pump();
    expect(remote.uploads, uploads + 2);
    expect(phone.read(watchHistoryProvider), isEmpty);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await tester.pump();
    expect(
      phone.read(watchHistoryProvider).single.position,
      const Duration(minutes: 22),
    );
    pc.dispose();
    phone.dispose();
  });

  testWidgets('playback during upload waits for the automatic batch', (
    tester,
  ) async {
    final remote = _Remote();
    final pc = _device(remote);
    await _sync(pc);
    Future<void> record(int minutes) => pc
        .read(watchHistoryProvider.notifier)
        .record(
          _watched(1, Duration.zero).item,
          position: Duration(minutes: minutes),
          duration: const Duration(minutes: 90),
        );
    await record(20);
    remote.afterUpload = () => record(21);
    final uploads = remote.uploads;
    await tester.pump(const Duration(minutes: 1));
    await tester.pump();
    expect(remote.uploads, uploads + 1);
    await tester.pump(const Duration(seconds: 59));
    expect(remote.uploads, uploads + 1);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(remote.uploads, uploads + 2);
    expect(
      (await remote.download())!.bundle.watch.entries.single.position,
      const Duration(minutes: 21),
    );
    pc.dispose();
  });

  testWidgets('resume pulls remote lists and progress after a recent sync', (
    tester,
  ) async {
    final remote = _Remote();
    final phone = _device(remote);
    final pc = _device(remote);
    await _sync(pc);
    await _sync(phone);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    await tester.pump();
    await tester.pump();
    await phone
        .read(watchListsProvider.notifier)
        .set(fakeTitle(1), WatchStatus.watching);
    await phone
        .read(watchHistoryProvider.notifier)
        .record(
          _watched(1, Duration.zero).item,
          position: const Duration(minutes: 37),
          duration: const Duration(minutes: 95),
        );
    await _sync(phone);
    expect(pc.read(watchHistoryProvider), isEmpty);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await tester.pump();
    expect(pc.read(watchListsProvider).single.status, WatchStatus.watching);
    final watched = pc.read(watchHistoryProvider).single;
    expect(watched.position, const Duration(minutes: 37));
    expect(watched.duration, const Duration(minutes: 95));
    await phone.read(watchListsProvider.notifier).set(fakeTitle(1), null);
    await _sync(phone);
    await _sync(pc);
    expect(pc.read(watchListsProvider), isEmpty);
    await _sync(phone);
    expect(phone.read(watchListsProvider), isEmpty);
    pc.dispose();
    phone.dispose();
  });

  test('devices that sync in turn end up with the same history', () async {
    final remote = _Remote();
    final phone = _device(
      remote,
      history: [_watched(1, const Duration(hours: 3))],
    );
    final pc = _device(
      remote,
      history: [_watched(2, const Duration(hours: 2))],
    );
    await _sync(phone);
    await _sync(pc);
    await _sync(phone);
    expect(_ids(phone), ['tt2', 'tt1']);
    expect(_ids(pc), ['tt2', 'tt1']);
  });

  test('the newer progress on either device wins', () async {
    final remote = _Remote();
    final phone = _device(
      remote,
      history: [_watched(1, const Duration(hours: 5))],
    );
    final pc = _device(
      remote,
      history: [_watched(1, const Duration(hours: 1))],
    );
    await _sync(phone);
    await _sync(pc);
    await _sync(phone);
    for (final d in [phone, pc]) {
      expect(
        d.read(watchHistoryProvider).single.updatedAt,
        _now.subtract(const Duration(hours: 1)),
      );
    }
  });

  test('a removal on one device reaches the other', () async {
    final remote = _Remote();
    final entries = [_watched(1, const Duration(hours: 3))];
    final phone = _device(remote, history: entries);
    final pc = _device(remote, history: entries);
    await _sync(phone);
    await _sync(pc);
    await phone.read(watchHistoryProvider.notifier).remove('tt1');
    await _sync(phone);
    await _sync(pc);
    expect(_ids(pc), isEmpty);
  });

  test(
    'a device that lost the race merges the winner and tries again',
    () async {
      final remote = _Remote();
      final phone = _device(
        remote,
        history: [_watched(1, const Duration(hours: 3))],
      );
      final pc = _device(
        remote,
        history: [_watched(2, const Duration(hours: 2))],
      );
      await _sync(phone);
      // The phone replaces the backup while the PC is between reading and
      // writing it.
      remote.afterDownload = () async {
        await phone
            .read(watchHistoryProvider.notifier)
            .record(
              (_watched(3, Duration.zero)).item,
              position: const Duration(minutes: 20),
              duration: const Duration(minutes: 90),
            );
        await _sync(phone);
      };
      await _sync(pc);
      expect(pc.read(backupProvider).error, isNull);
      expect(_ids(pc), containsAll(['tt1', 'tt2', 'tt3']));
      await _sync(phone);
      expect(_ids(phone), containsAll(['tt1', 'tt2', 'tt3']));
    },
  );

  test('devices in step stop rewriting the backup', () async {
    final remote = _Remote();
    final phone = _device(
      remote,
      history: [_watched(1, const Duration(hours: 3))],
    );
    final pc = _device(remote);
    await _sync(phone);
    await _sync(pc);
    await _sync(phone);
    final uploads = remote.uploads;
    await _sync(pc);
    await _sync(phone);
    expect(remote.uploads, uploads);
  });

  test(
    'followed series follow, each device keeping its own auto-download',
    () async {
      final remote = _Remote();
      final series = fakeTitle(2, series: true);
      final phone = _device(
        remote,
        followed: [following(series, episode: 3, watchedAt: _now)],
      );
      final pc = _device(remote);
      await _sync(phone);
      await _sync(pc);
      expect(pc.read(followedSeriesProvider).map((s) => s.id), [series.id]);
      final uploads = remote.uploads;
      await pc
          .read(followedSeriesProvider.notifier)
          .setAutoDownload(series.id, true);
      await _sync(pc);
      await _sync(phone);
      expect(remote.uploads, uploads);
      expect(phone.read(followedSeriesProvider).single.autoDownload, isNull);
    },
  );

  test('any number of devices converge, whatever order they sync in', () async {
    final remote = _Remote();
    final devices = [
      for (var i = 0; i < 4; i++)
        _device(
          remote,
          history: [_watched(i + 1, Duration(hours: i + 1))],
          followed: [
            following(
              fakeTitle(10 + i, series: true),
              episode: i + 1,
              watchedAt: _now.subtract(Duration(hours: i)),
            ),
          ],
        ),
    ];
    // One device drops a title the others also hold, and syncs first.
    await devices[0].read(watchHistoryProvider.notifier).remove('tt2');
    final random = Random(7);
    for (var round = 0; round < 3; round++) {
      for (final i in [0, 1, 2, 3]..shuffle(random)) {
        await _sync(devices[i]);
      }
    }
    // A last pass lets the final uploader's work reach everyone.
    for (final d in devices) {
      await _sync(d);
    }
    final histories = [for (final d in devices) _ids(d).toSet()];
    final followed = [
      for (final d in devices)
        d.read(followedSeriesProvider).map((s) => s.id).toSet(),
    ];
    for (final h in histories) {
      expect(h, histories.first);
    }
    for (final f in followed) {
      expect(f, followed.first);
      expect(f, hasLength(4));
    }
    expect(histories.first, {'tt1', 'tt3', 'tt4'});
    final uploads = remote.uploads;
    for (final d in devices) {
      await _sync(d);
    }
    expect(remote.uploads, uploads);
  });
}
