import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/imdb/models.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/player/next_warmup.dart';
import 'package:sentorr/player/stream/prepared_stream.dart';
import 'package:sentorr/torrents/resolution_models.dart';

import '../support/fake_torrents.dart';

class _Preparation extends PreparedStreams {
  _Preparation() : super(create: (_, _) => throw StateError('unused'));
  int calls = 0, clears = 0;
  PlaybackItem? _item;
  TorrentCandidate? _candidate;
  @override
  void start(
    PlaybackItem item,
    TorrentCandidate candidate, {
    Duration lifetime = const Duration(minutes: 1),
  }) {
    calls++;
    _item = item;
    _candidate = candidate;
  }

  @override
  TorrentCandidate? candidateFor(String itemId) =>
      _item?.id == itemId ? _candidate : null;

  @override
  void clear() {
    clears++;
    _item = null;
    _candidate = null;
  }
}

void main() {
  final items = [
    for (var n = 1; n <= 3; n++)
      PlaybackItem(
        title: ImdbTitle(id: 'tt$n', title: 'Episode $n'),
      ),
  ];
  final queue = PlayQueue(items: items, index: 0, kind: QueueKind.episodes);
  final candidate = TorrentCandidate(
    release: fakeRelease(1),
    score: 1,
    qualityScore: 1,
    availabilityScore: 1,
    sizeScore: 1,
    requiresFileSelection: false,
  );
  for (final change in ['rewind', 'pause', 'available']) {
    test('late search respects $change', () async {
      final prepared = _Preparation();
      final gate = Completer<TorrentCandidate?>();
      var available = false;
      final warmup = NextTorrentWarmup(
        prepared: prepared,
        available: (_) => available,
        find: (_, _) => gate.future,
      );
      warmup.update(
        queue,
        const Duration(seconds: 550),
        const Duration(seconds: 600),
        playing: true,
      );
      if (change == 'available') available = true;
      if (change != 'available') {
        warmup.update(
          queue,
          Duration(seconds: change == 'rewind' ? 10 : 550),
          const Duration(seconds: 600),
          playing: change != 'pause',
        );
      }
      gate.complete(candidate);
      await Future<void>.delayed(Duration.zero);
      expect(prepared.calls, 0);
      warmup.dispose();
    });
  }
  test(
    'only warms a playing next item near the end, once per queue target',
    () async {
      final prepared = _Preparation();
      var searches = 0;
      final warmup = NextTorrentWarmup(
        prepared: prepared,
        available: (_) => false,
        find: (_, _) async {
          searches++;
          return candidate;
        },
      );
      warmup.update(
        queue,
        const Duration(seconds: 100),
        const Duration(seconds: 600),
        playing: true,
      );
      warmup.update(
        queue,
        const Duration(seconds: 220),
        const Duration(seconds: 300),
        playing: false,
      );
      expect(searches, 0);
      warmup.update(
        queue,
        const Duration(seconds: 220),
        const Duration(seconds: 300),
        playing: true,
      );
      await Future<void>.delayed(Duration.zero);
      warmup.update(
        queue,
        const Duration(seconds: 230),
        const Duration(seconds: 300),
        playing: true,
      );
      expect(searches, 1);
      expect(prepared.calls, 1);
      warmup.dispose();
    },
  );
  test(
    'queue replacement and disposal suppress late search completion',
    () async {
      for (final dispose in [false, true]) {
        final prepared = _Preparation();
        final gate = Completer<TorrentCandidate?>();
        final warmup = NextTorrentWarmup(
          prepared: prepared,
          available: (_) => false,
          find: (_, _) => gate.future,
        );
        warmup.update(
          queue,
          const Duration(seconds: 220),
          const Duration(seconds: 300),
          playing: true,
        );
        if (dispose) {
          warmup.dispose();
        } else {
          warmup.update(null, Duration.zero, Duration.zero, playing: false);
        }
        gate.complete(candidate);
        await Future<void>.delayed(Duration.zero);
        expect(prepared.calls, 0);
        if (!dispose) warmup.dispose();
      }
    },
  );
  test('searches early but downloads only near the end', () async {
    final prepared = _Preparation();
    var searches = 0;
    final warmup = NextTorrentWarmup(
      prepared: prepared,
      available: (_) => false,
      find: (_, _) async {
        searches++;
        return candidate;
      },
    );
    final recommendations = PlayQueue(
      items: items,
      index: 0,
      kind: QueueKind.recommendations,
    );
    warmup.update(
      recommendations,
      const Duration(minutes: 7),
      const Duration(minutes: 10),
      playing: true,
    );
    await Future<void>.delayed(Duration.zero);
    expect((searches, prepared.calls), (1, 0));
    warmup.update(
      recommendations,
      const Duration(minutes: 9),
      const Duration(minutes: 10),
      playing: true,
    );
    expect((searches, prepared.calls), (1, 1));
    warmup.dispose();
  });
  test('existing offline/peer sources are not warmed', () {
    final prepared = _Preparation();
    var searches = 0;
    final warmup = NextTorrentWarmup(
      prepared: prepared,
      available: (_) => true,
      find: (_, _) async {
        searches++;
        return candidate;
      },
    );
    warmup.update(
      queue,
      const Duration(seconds: 220),
      const Duration(seconds: 300),
      playing: true,
    );
    expect(searches, 0);
    warmup.dispose();
  });

  for (final (target, cleared) in [(1, false), (2, true)]) {
    test('moving to item ${target + 1} after warming item 2 '
        '${cleared ? 'drops' : 'keeps'} the warmed stream', () async {
      final prepared = _Preparation();
      final warmup = NextTorrentWarmup(
        prepared: prepared,
        available: (_) => false,
        find: (_, _) async => candidate,
      );
      warmup.update(
        queue,
        const Duration(minutes: 9),
        const Duration(minutes: 10),
        playing: true,
      );
      await Future<void>.delayed(Duration.zero);
      expect(prepared.calls, 1);
      warmup.update(
        queue.at(target),
        Duration.zero,
        const Duration(minutes: 10),
        playing: false,
      );
      expect(prepared.clears, cleared ? 1 : 0);
      warmup.dispose();
      // Disposing never clears a stream already handed over or dropped.
      expect(prepared.clears, cleared ? 1 : 0);
    });
  }
}
