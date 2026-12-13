import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/settings/skip_settings.dart';
import 'package:sentorr/shared/persistence/json_file_store.dart';
import 'package:sentorr/skip/detect/season_match.dart';
import 'package:sentorr/skip/models.dart';
import 'package:sentorr/skip/store.dart';

import '../support/fake_paths.dart';

void main() {
  test('episode records survive a reload', () async {
    final paths = await temporaryAppPaths();
    final record = EpisodeRecord(
      mediaKey: 'torrent:test:0:1500000',
      head: PrintWindow(Uint32List.fromList([1, 2, 0xFFFFFFFF]), 0),
      segments: {
        SegmentKind.intro: const Segment(
          SegmentKind.intro,
          Duration(seconds: 145),
          Duration(seconds: 221),
          SkipSource.audio,
        ),
      },
    );
    await SkipStore(JsonFileStore(paths.skipSegmentsFile))
        .save('tt1/1', 3, record);
    final read = await SkipStore(JsonFileStore(paths.skipSegmentsFile))
        .season('tt1/1');
    expect(read.keys, [3]);
    expect(read[3]!.mediaKey, record.mediaKey);
    expect(read[3]!.head!.points, [1, 2, 0xFFFFFFFF]);
    expect(read[3]!.tail, isNull);
    final intro = read[3]!.segments[SegmentKind.intro]!;
    expect(
      (intro.start, intro.end, intro.source),
      (
        const Duration(seconds: 145),
        const Duration(seconds: 221),
        SkipSource.audio,
      ),
    );
  });

  test('keeps the most recent episodes and seasons', () async {
    final paths = await temporaryAppPaths();
    final store = SkipStore(JsonFileStore(paths.skipSegmentsFile));
    for (var e = 1; e <= SkipStore.maxEpisodes + 2; e++) {
      await store.save('tt1/1', e, const EpisodeRecord());
    }
    final season = await store.season('tt1/1');
    expect(season.length, SkipStore.maxEpisodes);
    expect(season.keys, isNot(contains(1)));
    expect(season.keys, contains(SkipStore.maxEpisodes + 2));
  });
}
