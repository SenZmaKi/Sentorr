import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/app/services.dart';
import 'package:sentorr/following/notifier.dart';
import 'package:sentorr/following/release_alerts.dart';
import 'package:sentorr/home/series_updates.dart';
import 'package:sentorr/titles/pick_up.dart';
import 'package:sentorr/imdb/models.dart';
import 'package:sentorr/notifications/notification_service.dart';
import 'package:sentorr/settings/models.dart';
import 'package:sentorr/settings/repository.dart';

import '../support/fake_following.dart';
import '../support/fake_history.dart';
import '../support/fake_lists.dart';
import '../support/fake_imdb.dart';

class _Notifications extends NotificationService {
  final shown = <String>[];
  final targets = <SeriesTarget>[];
  var permitted = true;

  @override
  Future<bool> showNewEpisode({
    required SeriesTarget target,
    required String title,
    required String body,
  }) async {
    if (!permitted) return false;
    shown.add('${target.seriesId} $body');
    targets.add(target);
    return true;
  }
}

/// Holds title details until [release] completes.
class _SlowImdb extends FakeImdbRepository {
  _SlowImdb(FakeImdbRepository from)
    : super(
        trending: from.trending,
        seasons: from.seasons,
        episodes: from.episodes,
      );
  final release = Completer<void>();
  final asked = Completer<void>();

  @override
  Future<ImdbTitleDetails> getTitleDetails(
    String id, {
    int previewLimit = 10,
    bool refresh = false,
    CancelToken? cancelToken,
  }) async {
    if (!asked.isCompleted) asked.complete();
    await release.future;
    return super.getTitleDetails(id, previewLimit: previewLimit);
  }
}

class _NoSettingsFile implements SettingsRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

ImdbDate _date(DateTime d) =>
    ImdbDate(year: d.year, month: d.month, day: d.day);

void main() {
  final now = DateTime.now();
  final series = fakeTitle(1, series: true);
  final imdb = FakeImdbRepository(
    trending: [series],
    seasons: {
      'tt1': [1],
    },
    episodes: {
      'tt1/1': [
        // Out once its day has ended in US Pacific time.
        for (final (n, days) in [(4, 7), (5, 2)])
          ImdbEpisode(
            title: ImdbTitle(id: 'tt91$n', title: 'Episode $n'),
            seasonNumber: 1,
            episodeNumber: n,
            releaseDate: _date(now.subtract(Duration(days: days))),
          ),
      ],
    },
  );

  (ProviderContainer, _Notifications) setUpWith(
    AppSettings settings, {
    FakeImdbRepository? source,
  }) {
    final notifications = _Notifications();
    final c = ProviderContainer(
      overrides: [
        imdbRepositoryProvider.overrideWithValue(source ?? imdb),
        notificationServiceProvider.overrideWithValue(notifications),
        initialSettingsProvider.overrideWithValue(settings),
        settingsRepositoryProvider.overrideWithValue(_NoSettingsFile()),
        ...watchingOverrides([series]),
        ...watchHistoryOverrides(),
        ...followedSeriesOverrides([
          following(
            series,
            episode: 4,
            watchedAt: now.subtract(const Duration(days: 3)),
          ),
        ]),
      ],
    );
    addTearDown(c.dispose);
    return (c, notifications);
  }

  test('notifies once about an episode the viewer is caught up to', () async {
    final (c, notifications) = setUpWith(const AppSettings());
    final alerts = c.read(releaseAlertsProvider);
    await alerts.check();
    expect(notifications.shown, ['tt1 S1 E5 · Episode 5']);
    expect(c.read(followedSeriesProvider).single.notified, 'tt915');
    await alerts.check();
    expect(notifications.shown, hasLength(1));
  });

  test('stays quiet when new episode notifications are off', () async {
    final (c, notifications) = setUpWith(
      const AppSettings(
        notifications: NotificationSettings(newEpisodes: false),
      ),
    );
    await c.read(releaseAlertsProvider).check();
    expect(notifications.shown, isEmpty);
    expect(c.read(followedSeriesProvider).single.notified, isNull);
  });

  test('a series muted during the check is not notified', () async {
    final slow = _SlowImdb(imdb);
    final (c, notifications) = setUpWith(const AppSettings(), source: slow);
    final checking = c.read(releaseAlertsProvider).check();
    await slow.asked.future;
    await c.read(followedSeriesProvider.notifier).setNotify('tt1', false);
    slow.release.complete();
    await checking;
    expect(notifications.shown, isEmpty);
  });

  test('a notification not permitted is offered again later', () async {
    final (c, notifications) = setUpWith(const AppSettings());
    final alerts = c.read(releaseAlertsProvider);
    notifications.permitted = false;
    await alerts.check();
    expect(c.read(followedSeriesProvider).single.notified, isNull);
    notifications.permitted = true;
    await alerts.check();
    expect(notifications.shown, ['tt1 S1 E5 · Episode 5']);
    expect(c.read(followedSeriesProvider).single.notified, 'tt915');
  });

  test('a check lets the shelves and Continue see what came out', () async {
    final (c, _) = setUpWith(const AppSettings());
    var updates = 0, picks = 0;
    c.listen(seriesUpdateProvider('tt1'), (_, _) => updates++);
    c.listen(pickUpProvider('tt1'), (_, _) => picks++);
    await c.read(seriesUpdateProvider('tt1').future);
    await c.read(pickUpProvider('tt1').future);
    updates = picks = 0;
    await c.read(releaseAlertsProvider).check();
    await c.pump();
    expect(updates, greaterThan(0));
    expect(picks, greaterThan(0));
  });
}
