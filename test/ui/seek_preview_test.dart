import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/player/preview/frame.dart';
import 'package:sentorr/player/preview/controller.dart';
import 'package:sentorr/player/preview/extractor.dart';
import 'package:sentorr/ui/pages/player/seek_bar.dart';
import 'package:sentorr/ui/pages/player/seek_track.dart';
import 'package:sentorr/ui/shared/theme/theme.dart';

void main() {
  // A 240×136 BGRA thumbnail, as the extractor captures it.
  final image = PreviewFrame(Uint8List(240 * 136 * 4), 240, 136, 240 * 4);
  testWidgets('a chapter is named with or without a thumbnail', (tester) async {
    final extractor = _PendingExtractor();
    final previews = PreviewController(
      source: () => 'file:///preview.mp4',
      allowed: () => true,
      extractor: extractor,
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: buildSentorrTheme(Brightness.dark),
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 600,
              child: SeekBar(
                position: Duration.zero,
                duration: const Duration(minutes: 10),
                downloaded: const [],
                chapters: const [(start: 0.0, end: 1.0, label: 'Intro')],
                previews: previews,
                onSeek: (_) {},
              ),
            ),
          ),
        ),
      ),
    );
    final rect = tester.getRect(find.byType(SeekBar));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: rect.center);
    await mouse.moveTo(rect.center + const Offset(1, 0));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byType(SeekTimeBubble), findsOneWidget);
    expect(find.textContaining('Intro ·'), findsOneWidget);
    expect(find.byType(Image), findsNothing);
    extractor.pending.complete(image);
    await tester.pumpAndSettle();
    expect(find.textContaining('Intro ·'), findsOneWidget);
    expect(find.byType(Image), findsOneWidget);
    expect(tester.takeException(), isNull);
    await mouse.removePointer();
    await tester.pumpWidget(const SizedBox.shrink());
    previews.dispose();
  });

  for (final brightness in Brightness.values) {
    for (final width in [160.0, 600.0]) {
      testWidgets('seek preview stays inside $width track in $brightness', (
        tester,
      ) async {
        for (final fraction in [0.0, 1.0]) {
          await tester.pumpWidget(
            MaterialApp(
              theme: buildSentorrTheme(brightness),
              home: Scaffold(
                body: Center(
                  child: SizedBox(
                    key: const Key('track'),
                    width: width,
                    height: 300,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        SeekTimeBubble(
                          image: image,
                          label: '7:38',
                          x: width * fraction,
                          width: width,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          final track = tester.getRect(find.byKey(const Key('track')));
          final thumbnail = tester.getRect(find.byType(Image));
          final time = tester.getRect(find.text('7:38'));
          expect(thumbnail.left, greaterThanOrEqualTo(track.left));
          expect(thumbnail.right, lessThanOrEqualTo(track.right));
          expect(time.top, greaterThan(thumbnail.bottom));
          expect(find.textContaining('preview'), findsNothing);
          final backing = tester
              .widgetList<Container>(find.byType(Container))
              .where(
                (container) =>
                    container.decoration is BoxDecoration &&
                    (container.decoration! as BoxDecoration).color != null,
              )
              .map(
                (container) => (container.decoration! as BoxDecoration).color,
              );
          expect(backing, contains(const Color(0xFF000000)));
          expect(tester.takeException(), isNull);
        }
      });
    }
  }
}

class _PendingExtractor implements FrameExtractor {
  final pending = Completer<PreviewFrame?>();

  @override
  Duration? get framePosition => null;
  @override
  Map<String, Object?> get timings => const {};
  @override
  Future<PreviewFrame?> extract(String source, Duration target) =>
      pending.future;
  @override
  Future<void> dispose() async {}
}
