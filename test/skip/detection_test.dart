import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/settings/skip_settings.dart';
import 'package:sentorr/shared/persistence/json_file_store.dart';
import 'package:sentorr/skip/detect/chapters.dart';
import 'package:sentorr/skip/detect/chromaprint.dart';
import 'package:sentorr/skip/detection.dart';
import 'package:sentorr/skip/introdb.dart';
import 'package:sentorr/skip/models.dart';
import 'package:sentorr/skip/screenshots.dart';
import 'package:sentorr/skip/store.dart';
import 'package:sentorr/skip/theintrodb.dart';

import '../support/fake_imdb.dart';
import '../support/fake_paths.dart';
import '../support/settle_downloads.dart';

/// Distinct notes, 0.4 s each, chosen by [seed]: stands in for music.
Int16List tune(int seed, int seconds) {
  final random = math.Random(seed);
  final samples = Int16List(seconds * sampleRate);
  var frequency = 0.0;
  for (var i = 0; i < samples.length; i++) {
    if (i % (sampleRate * 2 ~/ 5) == 0) {
      frequency = 220.0 * math.pow(2, random.nextInt(24) / 12);
    }
    samples[i] = (8000 * math.sin(2 * math.pi * frequency * i / sampleRate))
        .round();
  }
  return samples;
}

Int16List joined(List<Int16List> parts) =>
    Int16List.fromList([for (final p in parts) ...p]);

class FakePlayback implements SkipPlayback {
  FakePlayback(this.source);

  final positions_ = StreamController<Duration>.broadcast();

  @override
  final String source;

  @override
  late String? mediaKey = source;

  @override
  Stream<Duration> get positions => positions_.stream;

  bool ready = true;
  int chapterReads = 0;
  List<FileChapter> fileChapters = const [];

  @override
  bool readyFor(PlaybackItem item) => ready;

  @override
  Duration get duration => const Duration(minutes: 25);

  @override
  bool downloaded(double start, double end) => true;

  @override
  FrameSampler? sampler() => null;

  @override
  Future<List<FileChapter>> chapters() async {
    chapterReads++;
    return fileChapters;
  }
}

class NoIntroDb extends IntroDbClient {
  NoIntroDb() : super(Dio());

  int calls = 0;

  @override
  Future<EpisodeSegments> segments(
    String imdbId, {
    int? season,
    int? episode,
    CancelToken? cancelToken,
  }) async {
    calls++;
    return const EpisodeSegments();
  }
}

// The detector saves records in the background. Drain its actual writer before
// temporaryAppPaths removes the directory, including on a failed assertion.
SkipStore persistedStore(JsonFileStore file) {
  addTearDown(() => file.flushed);
  return SkipStore(file);
}

void main() {
  // The same 40 s intro after cold opens of different lengths.
  final intro = tune(99, 40);
  final heads = {
    'e1': joined([tune(1, 60), intro, tune(2, 400)]),
    'e2': joined([tune(3, 25), intro, tune(4, 435)]),
  };

  Future<EpisodeSegments> play(
    SkipStore store,
    String source,
    int episode,
  ) async {
    final playback = FakePlayback(source);
    final detection = SkipDetection(
      store: store,
      introDb: NoIntroDb(),
      settings: () => const SkipSettings(disabled: {SkipSource.introDb}),
      playback: playback,
      decode: (source, start, seconds) async => start == 0
          ? heads[source]!
          : tune(source.hashCode + start.round(), seconds.round()),
    );
    final series = fakeTitle(1, series: true);
    detection.follow(
      PlaybackItem(
        title: fakeTitle(10 + episode),
        series: series,
        season: 1,
        episode: episode,
      ),
    );
    // Detection reacts to playback positions once it has loaded the season;
    // fingerprinting can take a few seconds on a busy machine.
    bool done() {
      final opening = detection.status['Opening audio'] ?? '';
      return opening.contains('ms') || opening.startsWith('failed');
    }

    for (var i = 0; i < 500 && !done(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
      playback.positions_.add(Duration(seconds: i));
    }
    final segments = detection.segments.value;
    detection.dispose();
    await playback.positions_.close();
    return segments;
  }

  test('enabling IntroDB during playback starts its lookup once', () async {
    final paths = await temporaryAppPaths();
    final playback = FakePlayback('movie');
    final introDb = NoIntroDb();
    var settings = const SkipSettings(disabled: {SkipSource.introDb});
    final detection = SkipDetection(
      store: persistedStore(JsonFileStore(paths.skipSegmentsFile)),
      introDb: introDb,
      settings: () => settings,
      playback: playback,
    );
    addTearDown(detection.dispose);
    addTearDown(playback.positions_.close);
    detection.follow(PlaybackItem(title: fakeTitle(1)));
    await Future<void>.delayed(Duration.zero);
    expect(introDb.calls, 0);
    settings = settings.toggled(SkipSource.introDb, true);
    detection.settingsChanged();
    await Future<void>.delayed(Duration.zero);
    expect(introDb.calls, 1);
    detection.settingsChanged();
    expect(introDb.calls, 1);
  });

  test('TheIntroDB fills what IntroDB lacks, behind it, by episode', () async {
    final paths = await temporaryAppPaths();
    final playback = FakePlayback('movie');
    Segment seg(SegmentKind kind, int start, SkipSource source) => Segment(
      kind,
      Duration(seconds: start),
      Duration(seconds: start + 30),
      source,
    );
    final introDb = _Answering(
      EpisodeSegments({
        SegmentKind.intro: seg(SegmentKind.intro, 60, SkipSource.introDb),
      }),
    );
    final theIntroDb = _TheIntroDb(
      EpisodeSegments({
        SegmentKind.intro: seg(SegmentKind.intro, 90, SkipSource.theIntroDb),
        SegmentKind.recap: seg(SegmentKind.recap, 0, SkipSource.theIntroDb),
      }),
    );
    final detection = SkipDetection(
      store: persistedStore(JsonFileStore(paths.skipSegmentsFile)),
      introDb: introDb,
      theIntroDb: theIntroDb,
      settings: () => const SkipSettings(),
      playback: playback,
    );
    addTearDown(detection.dispose);
    addTearDown(playback.positions_.close);
    final series = fakeTitle(10), episode = fakeTitle(11);
    detection.follow(
      PlaybackItem(title: episode, series: series, season: 3, episode: 5),
    );
    // The season's cache is read from disk first.
    await settleUntil(
      () =>
          detection.status['TheIntroDB'] != null &&
          detection.status['TheIntroDB'] != 'looking up',
    );
    // IntroDB numbers as IMDb does; TheIntroDB is given the episode itself
    // to place in TMDB's numbering.
    expect(introDb.asked, [(series.id, 3, 5)]);
    expect(theIntroDb.asked, [episode.id]);
    final found = detection.segments.value;
    expect(found[SegmentKind.intro]!.source, SkipSource.introDb);
    expect(found[SegmentKind.recap]!.source, SkipSource.theIntroDb);
  });

  test(
    'old media positions cannot consume the new item chapter lookup',
    () async {
      final paths = await temporaryAppPaths();
      final playback = FakePlayback('movie')
        ..ready = false
        ..fileChapters = const [
          (time: 0.0, title: 'Opening'),
          (time: 90.0, title: 'Story'),
        ];
      final detection = SkipDetection(
        store: persistedStore(JsonFileStore(paths.skipSegmentsFile)),
        introDb: NoIntroDb(),
        settings: () => const SkipSettings(disabled: {SkipSource.introDb}),
        playback: playback,
      );
      addTearDown(detection.dispose);
      addTearDown(playback.positions_.close);
      detection.follow(PlaybackItem(title: fakeTitle(1)));
      await Future<void>.delayed(Duration.zero);
      playback.positions_.add(const Duration(seconds: 400));
      await Future<void>.delayed(Duration.zero);
      expect(detection.ready, isFalse);
      expect(playback.chapterReads, 0);
      expect(detection.segments.value.isEmpty, isTrue);

      playback
        ..ready = true
        ..fileChapters = const [
          (time: 10.0, title: 'Opening'),
          (time: 60.0, title: 'Story'),
        ];
      playback.positions_.add(const Duration(seconds: 400));
      await Future<void>.delayed(Duration.zero);
      expect(detection.ready, isTrue);
      expect(playback.chapterReads, 1);
      expect(
        detection.segments.value[SegmentKind.intro]?.start,
        const Duration(seconds: 10),
      );
    },
  );

  test('the second episode played finds the intro both share', () async {
    final paths = await temporaryAppPaths();
    final store = persistedStore(JsonFileStore(paths.skipSegmentsFile));
    // Nothing to compare with yet: the first episode plays its intro.
    expect((await play(store, 'e1', 1))[SegmentKind.intro], isNull);
    // Its fingerprint is saved in the background; episodes are minutes
    // apart in real use.
    final season = '${fakeTitle(1, series: true).id}/1';
    for (
      var i = 0;
      i < 100 && (await store.season(season))[1]?.head == null;
      i++
    ) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }

    final intro = (await play(store, 'e2', 2))[SegmentKind.intro]!;
    expect(intro.source, SkipSource.audio);
    expect(intro.start.inMilliseconds / 1000, closeTo(25, 1.5));
    expect(intro.end!.inMilliseconds / 1000, closeTo(65, 3));

    // Saved for rewatching and for paired devices.
    final saved = await store.season('${fakeTitle(1, series: true).id}/1');
    expect(saved[2]!.segments[SegmentKind.intro], isNotNull);
    expect(saved[1]!.head, isNotNull);
  });

  test('cached timings belong to their file and switching torrents rereads chapters', () async {
    final paths = await temporaryAppPaths();
    final store = persistedStore(JsonFileStore(paths.skipSegmentsFile));
    final series = fakeTitle(1, series: true);
    await store.save(
      '${series.id}/1',
      1,
      const EpisodeRecord(
        mediaKey: 'original-cut',
        segments: {
          SegmentKind.credits: Segment(
            SegmentKind.credits,
            Duration(seconds: 1400),
            null,
            SkipSource.video,
          ),
        },
      ),
    );
    final playback = FakePlayback('original-cut');
    final detection = SkipDetection(
      store: store,
      introDb: NoIntroDb(),
      settings: () =>
          const SkipSettings(disabled: {SkipSource.introDb, SkipSource.audio}),
      playback: playback,
    );
    addTearDown(detection.dispose);
    addTearDown(playback.positions_.close);
    detection.follow(
      PlaybackItem(title: fakeTitle(11), series: series, season: 1, episode: 1),
    );
    await Future<void>.delayed(Duration.zero);
    // Cached offsets wait for the actual file to open.
    expect(detection.segments.value.isEmpty, isTrue);
    playback.positions_.add(const Duration(seconds: 20));
    await Future<void>.delayed(Duration.zero);
    expect(
      detection.segments.value[SegmentKind.credits]?.start,
      const Duration(seconds: 1400),
    );
    expect(playback.chapterReads, 1);

    playback
      ..mediaKey = 'different-cut'
      ..fileChapters = const [
        (time: 1350.0, title: 'Credits'),
        (time: 1450.0, title: 'Post-credits'),
      ];
    playback.positions_.add(const Duration(seconds: 20));
    await Future<void>.delayed(Duration.zero);
    expect(detection.segments.value.isEmpty, isTrue);
    playback.positions_.add(const Duration(seconds: 21));
    await Future<void>.delayed(Duration.zero);
    expect(playback.chapterReads, 2);
    expect(
      detection.segments.value[SegmentKind.credits]?.start,
      const Duration(seconds: 1350),
    );
    expect(
      detection.segments.value[SegmentKind.credits]?.source,
      SkipSource.chapters,
    );
  });
}

class _Answering extends NoIntroDb {
  _Answering(this.found);

  final EpisodeSegments found;
  final asked = <(String, int?, int?)>[];

  @override
  Future<EpisodeSegments> segments(
    String imdbId, {
    int? season,
    int? episode,
    CancelToken? cancelToken,
  }) async {
    asked.add((imdbId, season, episode));
    return found;
  }
}

class _TheIntroDb extends TheIntroDbClient {
  _TheIntroDb(this.found) : super(Dio(), (id, {cancelToken}) async => null);

  final EpisodeSegments found;
  final asked = <String>[];

  @override
  Future<EpisodeSegments> segments(
    String imdbId, {
    required bool episode,
    CancelToken? cancelToken,
  }) async {
    asked.add(imdbId);
    return found;
  }
}
