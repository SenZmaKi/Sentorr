import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/player/preview/controller.dart';
import 'package:sentorr/player/preview/extractor.dart';
import 'package:sentorr/player/preview/frame.dart';

/// A frame whose pixels are [bytes], so tests can tell frames apart.
PreviewFrame frame(List<int> bytes) =>
    PreviewFrame(Uint8List.fromList(bytes), 1, 1, bytes.length);

class FakeExtractor extends PreviewExtractor {
  final calls = <Duration>[];
  final pending = <Completer<PreviewFrame?>>[];
  @override
  Future<PreviewFrame?> extract(String source, Duration target) {
    calls.add(target);
    framePosition = target - const Duration(seconds: 1);
    final next = Completer<PreviewFrame?>();
    pending.add(next);
    return next.future;
  }

  var disposals = 0;

  @override
  Future<void> dispose() async => disposals++;
}

void main() {
  testWidgets('a pointer that never rests still gets pictures', (tester) async {
    final extractor = FakeExtractor();
    final controller = PreviewController(
      source: () => 'local',
      allowed: () => true,
      extractor: extractor,
    );
    for (var i = 0; i < 10; i++) {
      controller.request(Duration(seconds: 100 + i * 5));
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(extractor.calls, hasLength(1));
    extractor.pending.last.complete(frame([1]));
    await tester.pump();
    expect(controller.value?.pixels, [1]);
    expect(controller.stale, isFalse);
    controller.request(const Duration(minutes: 20));
    expect(controller.stale, isTrue);
    controller.dispose();
  });

  testWidgets('a wait for data holds back only what is not here', (
    tester,
  ) async {
    final extractor = FakeExtractor();
    var waiting = true;
    final controller = PreviewController(
      source: () => 'local',
      allowed: () => !waiting,
      available: (target) => target.inSeconds < 60 ? true : null,
      extractor: extractor,
    );
    controller.request(const Duration(seconds: 80));
    await tester.pump(const Duration(milliseconds: 400));
    expect(extractor.calls, isEmpty);
    // The finger has not moved.
    waiting = false;
    await tester.pump(const Duration(milliseconds: 200));
    expect(extractor.calls, [const Duration(seconds: 80)]);
    extractor.pending.last.complete(frame([1]));
    await tester.pump();
    waiting = true;
    controller.request(const Duration(seconds: 10));
    await tester.pump(const Duration(milliseconds: 200));
    expect(extractor.calls.last, const Duration(seconds: 10));
    extractor.pending.last.complete(frame([2]));
    await tester.pump();
    controller.dispose();
  });

  testWidgets(
    'stats count extraction, cache hits and failures without logging',
    (tester) async {
      final extractor = FakeExtractor();
      final controller = PreviewController(
        source: () => 'local',
        allowed: () => true,
        extractor: extractor,
      );
      expect(controller.metrics['averageExtractionMs'], isNull);
      controller.request(const Duration(seconds: 10));
      await tester.pump(const Duration(milliseconds: 181));
      expect(controller.metrics['busy'], true);
      extractor.pending.last.complete(frame([1, 2]));
      await tester.pump();
      expect(controller.metrics['attempts'], 1);
      expect(controller.metrics['cacheBytes'], 2);
      expect(controller.metrics['lastExtractionMs'], isA<int>());
      expect(controller.metrics['lastRequestMs'], isA<int>());
      controller.request(null);
      controller.request(const Duration(seconds: 11));
      expect(controller.metrics['cacheHits'], 1);
      controller.request(const Duration(seconds: 20));
      await tester.pump(const Duration(milliseconds: 181));
      extractor.pending.last.complete(null);
      await tester.pump();
      expect(controller.metrics['attempts'], 2);
      expect(controller.metrics['failures'], 1);
      expect(controller.metrics['busy'], false);
      controller.dispose();
    },
  );

  testWidgets(
    'availability is checked after retaining and ignores obsolete results',
    (tester) async {
      final extractor = FakeExtractor();
      final checks = <int, Completer<bool?>>{};
      final controller = PreviewController(
        source: () => 'local',
        allowed: () => true,
        extractor: extractor,
        available: (target) => target.inSeconds == 10
            ? true
            : checks.putIfAbsent(target.inSeconds, Completer<bool?>.new).future,
      );
      controller.request(const Duration(seconds: 11));
      await tester.pump(const Duration(milliseconds: 181));
      extractor.pending.last.complete(frame([1]));
      await tester.pump();
      controller.request(const Duration(seconds: 16));
      expect(controller.value?.pixels, [1]);
      await tester.pump(const Duration(milliseconds: 181));
      expect(controller.value?.pixels, [
        1,
      ]); // Held while validation is pending.
      controller.request(const Duration(seconds: 21));
      checks[15]!.complete(false); // Belongs to a position already left.
      await tester.pump();
      expect(controller.value?.pixels, [1]);
      await tester.pump(const Duration(milliseconds: 181));
      checks[20]!.complete(false);
      await tester.pump();
      expect(controller.value, isNull);
      expect(extractor.calls.length, 1); // Missing region never decoded.
      controller.request(const Duration(seconds: 11));
      expect(controller.value?.pixels, [1]);
      controller.request(const Duration(seconds: 26));
      await tester.pump(const Duration(milliseconds: 181));
      checks[25]!.complete(null); // Unknown coverage retains while decoding.
      await tester.pump();
      expect(controller.value?.pixels, [1]);
      expect(extractor.calls.last, const Duration(seconds: 25));
      extractor.pending.last.complete(frame([2]));
      await tester.pump();
      expect(controller.value?.pixels, [2]);
      controller.dispose();
    },
  );

  testWidgets(
    'five-second buckets hold the last preview across short and far moves',
    (tester) async {
      final extractor = FakeExtractor();
      var source = 'first';
      final controller = PreviewController(
        source: () => source,
        allowed: () => true,
        extractor: extractor,
      );
      controller.request(const Duration(seconds: 11));
      await tester.pump(const Duration(milliseconds: 181));
      expect(extractor.calls.single, const Duration(seconds: 10));
      extractor.pending.last.complete(frame([1]));
      await tester.pump();
      final changes = <List<int>?>[];
      controller.addListener(() => changes.add(controller.value?.pixels));
      controller.request(const Duration(seconds: 16));
      expect(controller.value?.pixels, [1]);
      expect(controller.framePosition, const Duration(seconds: 9));
      await tester.pump(const Duration(milliseconds: 181));
      expect(extractor.calls.last, const Duration(seconds: 15));
      extractor.pending.last.complete(frame([2]));
      await tester.pump();
      expect(controller.value?.pixels, [2]);
      expect(changes, isNotEmpty);
      expect(changes.every((image) => image != null), isTrue);
      expect(changes.last, [2]); // Target changes never empty the image.
      controller.request(const Duration(seconds: 21));
      expect(controller.value?.pixels, [2]);
      // Moving within a new bucket keeps the previously displayed image.
      controller.request(const Duration(seconds: 22));
      expect(controller.value?.pixels, [2]);
      controller.request(const Duration(seconds: 2001));
      expect(controller.value?.pixels, [2]);
      controller.request(const Duration(seconds: 16));
      expect(controller.value?.pixels, [2]);
      source = 'second';
      controller.request(const Duration(seconds: 16));
      expect(controller.value, isNull);
      controller.dispose();
    },
  );

  testWidgets(
    'an old image is marked stale, and goes when its successor fails',
    (tester) async {
      final extractor = FakeExtractor();
      final controller = PreviewController(
        source: () => 'local',
        allowed: () => true,
        extractor: extractor,
      );
      controller.request(const Duration(seconds: 11));
      await tester.pump(const Duration(milliseconds: 181));
      extractor.pending.last.complete(frame([1]));
      await tester.pump();
      controller.request(const Duration(seconds: 61));
      await tester.pump(const Duration(milliseconds: 181));
      expect(controller.value?.pixels, [1]);
      expect(controller.stale, isTrue);
      extractor.pending.last.complete(null);
      await tester.pump();
      expect(controller.value, isNull);
      controller.request(const Duration(seconds: 11));
      expect(controller.value?.pixels, [1]);
      expect(controller.stale, isFalse);
      controller.request(const Duration(seconds: 91));
      await tester.pump(const Duration(milliseconds: 181));
      controller.request(null);
      expect(controller.value, isNull);
      extractor.pending.last.complete(frame([3]));
      await tester.pump();
      expect(controller.value, isNull);
      controller.dispose();
    },
  );

  testWidgets('precise requests retain the pointer timestamp', (tester) async {
    final extractor = FakeExtractor();
    final controller = PreviewController(
      source: () => 'local',
      allowed: () => true,
      extractor: extractor,
      bucket: const Duration(milliseconds: 1),
    );
    controller.request(const Duration(milliseconds: 12345));
    await tester.pump(const Duration(milliseconds: 181));
    expect(extractor.calls.single, const Duration(milliseconds: 12345));
    extractor.pending.single.complete(frame([1]));
    await tester.pump();
    controller.dispose();
  });

  testWidgets(
    'debounces within buckets, serializes and settles on the latest',
    (tester) async {
      final diagnostics = <Map<String, Object?>>[];
      final extractor = FakeExtractor();
      final controller = PreviewController(
        source: () => 'local',
        allowed: () => true,
        extractor: extractor,
        onDiagnostic: diagnostics.add,
      );
      controller.request(const Duration(seconds: 11));
      await tester.pump(const Duration(milliseconds: 100));
      controller.request(const Duration(seconds: 12));
      await tester.pump(const Duration(milliseconds: 81));
      expect(extractor.calls, [const Duration(seconds: 10)]);
      controller.request(const Duration(seconds: 31));
      await tester.pump(const Duration(milliseconds: 200));
      expect(extractor.calls.length, 1);
      extractor.pending.first.complete(frame([1]));
      await tester.pump();
      // Near enough to go on with.
      expect(controller.value?.pixels, [1]);
      await tester.pump(const Duration(milliseconds: 180));
      expect(extractor.calls.last, const Duration(seconds: 30));
      extractor.pending.last.complete(frame([2]));
      await tester.pump();
      expect(controller.value?.pixels, [2]);
      controller.request(const Duration(seconds: 11));
      expect(controller.value?.pixels, [1]);
      expect(controller.hits, 1);
      expect(diagnostics.where((e) => e['event'] == 'start').length, 2);
      final ends = diagnostics.where((e) => e['event'] == 'end').toList();
      expect(ends.first['displayed'], isTrue);
      expect(ends.last['displayed'], isTrue);
      expect(controller.framePosition, const Duration(seconds: 9));
      controller.dispose();
    },
  );

  testWidgets('a target skipped while playback was busy is retried', (
    tester,
  ) async {
    final extractor = FakeExtractor();
    var allowed = false;
    final controller = PreviewController(
      source: () => 'local',
      allowed: () => allowed,
      extractor: extractor,
    );
    controller.request(const Duration(seconds: 10));
    await tester.pump(const Duration(milliseconds: 181));
    expect(extractor.calls, isEmpty);
    allowed = true;
    controller.request(const Duration(seconds: 11));
    await tester.pump(const Duration(milliseconds: 181));
    expect(extractor.calls, hasLength(1));
    extractor.pending.last.complete(frame([1]));
    await tester.pump();
    controller.request(const Duration(seconds: 12));
    await tester.pump(const Duration(milliseconds: 181));
    expect(extractor.calls, hasLength(1));
    controller.dispose();
  });

  testWidgets('releases the decoder after five idle minutes', (tester) async {
    final extractor = FakeExtractor();
    final controller = PreviewController(
      source: () => 'local',
      allowed: () => true,
      extractor: extractor,
    );
    controller.request(const Duration(seconds: 10));
    await tester.pump(const Duration(milliseconds: 181));
    extractor.pending.last.complete(frame([1]));
    await tester.pump();
    await tester.pump(const Duration(minutes: 4, seconds: 59));
    expect(extractor.disposals, 0);
    // Another extraction restarts the wait.
    controller.request(const Duration(seconds: 30));
    await tester.pump(const Duration(milliseconds: 181));
    extractor.pending.last.complete(frame([2]));
    await tester.pump();
    await tester.pump(const Duration(minutes: 4, seconds: 59));
    expect(extractor.disposals, 0);
    await tester.pump(const Duration(seconds: 2));
    expect(extractor.disposals, 1);
    controller.dispose();
  });
}
