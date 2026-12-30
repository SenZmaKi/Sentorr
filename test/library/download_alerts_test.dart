import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/app/services.dart';
import 'package:sentorr/downloads/manager.dart';
import 'package:sentorr/downloads/models.dart';
import 'package:sentorr/downloads/queue.dart';
import 'package:sentorr/library/download_alerts.dart';
import 'package:sentorr/library/download_place.dart';
import 'package:sentorr/notifications/notification_service.dart';
import 'package:sentorr/settings/models.dart';

import '../support/fake_library.dart';

class _Queue implements DownloadQueue {
  final changed = StreamController<List<DownloadItem>>.broadcast();

  @override
  List<DownloadItem> get items => const [];

  @override
  Stream<List<DownloadItem>> get changes => changed.stream;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Notifications implements NotificationService {
  final shown = <String>[];

  @override
  Future<void> showDownload({
    required String key,
    required String title,
    required String body,
    DownloadPlace? place,
  }) async => shown.add(title);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('a retried download is told about again when it finishes', () async {
    final queue = _Queue();
    final notifications = _Notifications();
    final c = ProviderContainer(
      overrides: [
        downloadQueueProvider.overrideWithValue(queue),
        notificationServiceProvider.overrideWithValue(notifications),
        initialSettingsProvider.overrideWithValue(const AppSettings()),
        ...libraryOverrides(),
      ],
    );
    addTearDown(c.dispose);
    final alerts = c.read(downloadAlertsProvider)..start();
    final item = DownloadItem(
      id: 'd1',
      job: TorrentDownloadJob(
        title: 'Movie',
        destinationDirectory: '/',
        magnet: Uri.parse('magnet:?xt=urn:btih:1'),
      ),
    );

    Future<void> emit(DownloadStatus status) async {
      queue.changed.add([item.withStatus(status)]);
      await pumpEventQueue();
      await alerts.shown;
    }

    await emit(DownloadStatus.downloading);
    await emit(DownloadStatus.failed);
    await emit(DownloadStatus.failed);
    await emit(DownloadStatus.preparing);
    await emit(DownloadStatus.downloading);
    await emit(DownloadStatus.completed);
    await emit(DownloadStatus.completed);
    expect(notifications.shown, ['Download failed', 'Download complete']);
  });
}
