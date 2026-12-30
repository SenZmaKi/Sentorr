import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/library/download_place.dart';
import 'package:sentorr/notifications/notification_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const notifications = MethodChannel(
    'dexterous.com/flutter/local_notifications',
  );
  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    MacOSFlutterLocalNotificationsPlugin.registerWith();
  });
  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    messenger.setMockMethodCallHandler(notifications, null);
  });
  test('permission recovers after an external grant', () async {
    var permitted = false, requests = 0, shows = 0;
    messenger.setMockMethodCallHandler(notifications, (call) async {
      if (call.method == 'initialize') return true;
      if (call.method == 'requestPermissions') {
        requests++;
        return permitted;
      }
      if (call.method == 'show') shows++;
      return null;
    });
    final service = NotificationService();
    addTearDown(service.dispose);
    expect(await service.requestPermission(), false);
    permitted = true;
    await service.showDownload(key: 'fixture', title: 'Done', body: 'fixture');
    expect(requests, 2);
    expect(shows, 1);
  });
  test('launch payload is requested and dispatched', () async {
    final calls = <String>[];
    messenger.setMockMethodCallHandler(notifications, (call) async {
      calls.add(call.method);
      if (call.method == 'initialize') return true;
      if (call.method == 'getNotificationAppLaunchDetails') {
        return {
          'notificationLaunchedApp': true,
          'notificationResponse': {
            'notificationResponseType': 0,
            'payload': 'downloads:',
          },
        };
      }
      return null;
    });
    final service = NotificationService();
    addTearDown(service.dispose);
    final targets = <NotificationTarget>[];
    final sub = service.taps.listen(targets.add);
    addTearDown(sub.cancel);
    expect(await service.initialize(), true);
    await Future<void>.delayed(Duration.zero);
    expect(calls, ['initialize', 'getNotificationAppLaunchDetails']);
    expect(targets.single, isA<DownloadsTarget>());
  });
  test(
    'cold launch target waits for a listener and is consumed once',
    () async {
      messenger.setMockMethodCallHandler(notifications, (call) async {
        if (call.method == 'initialize') return true;
        if (call.method == 'getNotificationAppLaunchDetails') {
          return {
            'notificationLaunchedApp': true,
            'notificationResponse': {
              'notificationResponseType': 0,
              'payload': 'downloads:',
            },
          };
        }
        return null;
      });
      final service = NotificationService();
      addTearDown(service.dispose);
      await service.initialize();
      expect(service.takePendingTargets().single, isA<DownloadsTarget>());
      expect(service.takePendingTargets(), isEmpty);
      await service.initialize();
      expect(service.takePendingTargets(), isEmpty);
    },
  );

  group('payloads', () {
    test('name the episode, with any title', () {
      final target = NotificationTarget.parse(
        const SeriesTarget(
          'tt1',
          title: 'What? A & B: 100%',
          season: 2,
          episodeId: 'tt9',
        ).payload,
      );
      expect(
        target,
        isA<SeriesTarget>()
            .having((t) => t.seriesId, 'series', 'tt1')
            .having((t) => t.title, 'title', 'What? A & B: 100%')
            .having((t) => t.season, 'season', 2)
            .having((t) => t.episodeId, 'episode', 'tt9'),
      );
    });

    test('name a place in Downloads', () {
      DownloadPlace? round(DownloadPlace? place) =>
          (NotificationTarget.parse(DownloadsTarget(place).payload)!
                  as DownloadsTarget)
              .place;
      expect(
        round(const DownloadedItem('tt9')),
        isA<DownloadedItem>().having((p) => p.id, 'id', 'tt9'),
      );
      expect(
        round(const DownloadedSeason('tt1', 3)),
        isA<DownloadedSeason>()
            .having((p) => p.seriesId, 'series', 'tt1')
            .having((p) => p.season, 'season', 3),
      );
      expect(round(null), isNull);
    });

    test('from older versions still open', () {
      expect(
        NotificationTarget.parse('series:tt1'),
        isA<SeriesTarget>()
            .having((t) => t.seriesId, 'series', 'tt1')
            .having((t) => t.episodeId, 'episode', isNull),
      );
      expect(NotificationTarget.parse('downloads:'), isA<DownloadsTarget>());
      expect(
        NotificationTarget.parse('downloads:tt1?season=%ZZ'),
        isA<DownloadsTarget>().having((t) => t.place, 'place', isNull),
      );
    });
  });
}
