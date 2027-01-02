import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/backup/watch_backup.dart';
import 'package:sentorr/imdb/models.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/watching/history_log.dart';
import 'package:sentorr/watching/models.dart';
import 'package:sentorr/watching/notifier.dart';

import '../support/fake_history.dart';
import '../support/fake_imdb.dart';

const _hour = Duration(hours: 1);
final _series = fakeTitle(2, series: true);

PlaybackItem _episode(int n) => PlaybackItem(
  title: ImdbTitle(id: 'tt2$n', title: 'Episode $n'),
  series: _series,
  season: 1,
  episode: n,
);

WatchEntry _entry(PlaybackItem item, DateTime at) =>
    WatchEntry.of(item, position: _hour, duration: _hour, at: at);

ProviderContainer _device() {
  final container = ProviderContainer(overrides: watchHistoryOverrides());
  addTearDown(container.dispose);
  return container;
}

void main() {
  group('removing one episode', () {
    Future<void> watch(ProviderContainer c, int n) => c
        .read(watchHistoryProvider.notifier)
        .record(
          _episode(n),
          position: const Duration(minutes: 20),
          duration: _hour,
        );
    List<String> ids(ProviderContainer c) => [
      for (final e in c.read(watchHistoryProvider)) e.id,
    ];

    test('leaves the others, here and on a synced device', () async {
      final here = _device(), there = _device();
      final history = here.read(watchHistoryProvider.notifier);
      final other = there.read(watchHistoryProvider.notifier);
      await watch(here, 1);
      await watch(here, 2);
      await other.merge(history.snapshot);
      expect(ids(there), ['tt22', 'tt21']);

      await history.removeViewings([
        for (final e in here.read(watchHistoryProvider))
          if (e.id == 'tt21') e.viewingKey,
      ]);
      expect(ids(here), ['tt22']);
      // The other device still has it, and must not bring it back.
      await history.merge(other.snapshot);
      expect(ids(here), ['tt22']);
      await other.merge(
        WatchBackup.decode(WatchBackup.encode(history.snapshot)),
      );
      expect(ids(there), ['tt22']);
    });

    test('does not outlast watching it again', () async {
      final here = _device(), there = _device();
      final history = here.read(watchHistoryProvider.notifier);
      await watch(here, 1);
      await history.removeViewings([
        for (final e in here.read(watchHistoryProvider))
          if (e.id == 'tt21') e.viewingKey,
      ]);
      await watch(here, 1);
      await there.read(watchHistoryProvider.notifier).merge(history.snapshot);
      expect(ids(there), ['tt21']);
    });
  });

  group('watching it again', () {
    const end = Duration(minutes: 58);
    Future<void> at(ProviderContainer c, Duration position) => c
        .read(watchHistoryProvider.notifier)
        .record(_episode(1), position: position, duration: _hour);
    WatchEntry entry(ProviderContainer c) =>
        c.read(watchHistoryProvider).single;
    Future<void> sync(ProviderContainer from, ProviderContainer to) => to
        .read(watchHistoryProvider.notifier)
        .merge(
          WatchBackup.decode(
            WatchBackup.encode(
              from.read(watchHistoryProvider.notifier).snapshot,
            ),
          ),
        );
    Future<ProviderContainer> twice() async {
      final c = _device();
      await at(c, const Duration(minutes: 5));
      await at(c, end);
      await at(c, const Duration(minutes: 1));
      await at(c, const Duration(minutes: 20));
      return c;
    }

    test('is a viewing of its own, and where it resumes', () async {
      final c = await twice();
      expect([for (final v in entry(c).viewings) v.seen], [false, true]);
      expect([for (final v in entry(c).viewings) v.again], [true, false]);
      expect(entry(c).position, const Duration(minutes: 20));
    });

    test('is not its last minutes, nor a moment of its start', () async {
      final c = _device();
      await at(c, const Duration(minutes: 5));
      await at(c, end);
      await at(c, const Duration(seconds: 10));
      expect(entry(c).position, end);
      await at(c, const Duration(minutes: 50));
      expect(entry(c).viewings, hasLength(1));
    });

    test('is kept by every device, whoever watched it', () async {
      final here = await twice(), there = _device();
      await sync(here, there);
      await at(there, end);
      await at(there, const Duration(minutes: 3));
      await at(here, const Duration(minutes: 30));
      await sync(there, here);
      await sync(here, there);
      for (final c in [here, there]) {
        expect(
          [for (final v in entry(c).viewings) v.seen],
          [false, true, true],
        );
      }
    });

    test('either viewing is removed without the other, for good', () async {
      for (final i in [0, 1]) {
        final here = await twice(), there = _device();
        await sync(here, there);
        final viewings = entry(here).viewings;
        await here.read(watchHistoryProvider.notifier).removeViewings([
          viewings[i].viewingKey,
        ]);
        await sync(there, here);
        await sync(here, there);
        for (final c in [here, there]) {
          expect(
            [for (final v in entry(c).viewings) v.viewingKey],
            [viewings[1 - i].viewingKey],
          );
        }
      }
    });
  });

  test('a day folds episodes watched in a row, not across a movie', () {
    DateTime at(int day, int hour) => DateTime(2026, 12, day, hour);
    final days = historyDays([
      _entry(_episode(1), at(4, 18)),
      _entry(_episode(2), at(4, 19)),
      _entry(PlaybackItem(title: fakeTitle(1)), at(4, 20)),
      _entry(_episode(3), at(4, 23)),
      _entry(_episode(4), at(5, 0)),
    ]);
    expect(
      [
        for (final d in days)
          [
            for (final r in d.runs) [for (final e in r.entries) e.id],
          ],
      ],
      [
        [
          ['tt24'],
        ],
        [
          ['tt23'],
          ['tt1'],
          ['tt22', 'tt21'],
        ],
      ],
    );
  });

  test('columns widen from days to weeks to months, losing nothing', () {
    final now = DateTime(2026, 12, 18, 12);
    for (final (ago, unit) in [
      (0, HistoryUnit.day),
      (40, HistoryUnit.day),
      (300, HistoryUnit.week),
      (1500, HistoryUnit.month),
    ]) {
      final entries = [
        _entry(_episode(1), now),
        _entry(_episode(2), DateTime(2026, 12, 18 - ago, 1)),
      ];
      final columns = historyColumns(entries, most: 60, now: now);
      expect(columns.first.span.unit, unit, reason: '$ago days ago');
      expect(columns.length, inInclusiveRange(14, 60));
      expect(columns.expand((c) => c.entries), unorderedEquals(entries));
      expect(columns.last.span.holds(now), isTrue);
    }
  });
}
