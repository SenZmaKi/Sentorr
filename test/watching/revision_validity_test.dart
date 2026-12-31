import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/following/models.dart';
import 'package:sentorr/following/snapshot.dart';
import 'package:sentorr/lists/models.dart';
import 'package:sentorr/lists/snapshot.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/shared/state_clock.dart';
import 'package:sentorr/watching/models.dart';

import '../support/fake_following.dart';
import '../support/fake_imdb.dart';

/// Revisions a corrupt file or a hostile peer could send.
const _outOfRange = [-1, maxRevision + 1];

void main() {
  final title = fakeTitle(1);
  final series = fakeTitle(2, series: true);

  test('watch entries with out-of-range revisions are skipped', () {
    final json = WatchEntry.of(
      PlaybackItem(title: title),
      position: const Duration(minutes: 1),
      duration: const Duration(hours: 1),
    ).toJson();
    expect(WatchEntry.fromJson({...json, 'revision': 7})?.revision, 7);
    expect(WatchEntry.fromJson({...json}..remove('revision'))?.revision, 0);
    for (final revision in _outOfRange) {
      expect(WatchEntry.fromJson({...json, 'revision': revision}), isNull);
    }
  });

  test('list entries with out-of-range revisions are skipped', () {
    final json = ListEntry(
      title: title,
      status: WatchStatus.values.first,
      updatedAt: DateTime(2026),
    ).toJson();
    expect(ListEntry.fromJson({...json, 'revision': 7})?.revision, 7);
    for (final revision in _outOfRange) {
      final bad = {...json, 'revision': revision};
      expect(ListEntry.fromJson(bad), isNull);
      // A peer's snapshot keeps its other entries.
      final snapshot = ListsSnapshot.fromJson({
        'entries': [bad, json],
      });
      expect(snapshot.entries, hasLength(1));
    }
  });

  test('followed series with out-of-range revisions are skipped', () {
    final json = following(series, episode: 2).toJson();
    expect(FollowedSeries.fromJson({...json, 'revision': 7})?.revision, 7);
    for (final revision in _outOfRange) {
      for (final field in ['revision', 'notifyRevision', 'notifiedRevision']) {
        final bad = {...json, field: revision};
        expect(FollowedSeries.fromJson(bad), isNull, reason: field);
        expect(
          FollowedSnapshot.fromJson({
            'series': [bad],
          }).series,
          isEmpty,
        );
      }
      final watch = {
        'through': 3,
        'revision': revision,
        'updatedAt': '2026-01-01T00:00:00Z',
      };
      final parsed = FollowedSeries.fromJson({
        ...json,
        'seasonWatches': {'1': watch},
      });
      expect(parsed?.before?.seasons, isEmpty);
    }
  });
}
