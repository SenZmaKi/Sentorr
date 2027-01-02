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

      await history.removeItems(['tt21']);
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
      await history.removeItems(['tt21']);
      await watch(here, 1);
      await there.read(watchHistoryProvider.notifier).merge(history.snapshot);
      expect(ids(there), ['tt21']);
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
