import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:sentorr/player/stream/subtitles.dart';
import 'package:sentorr/settings/subtitle_style.dart';
import 'package:sentorr/ui/pages/player/captions_view.dart';
import 'package:sentorr/ui/shared/layout/adaptive.dart';
import 'package:sentorr/ui/shared/theme/theme.dart';

import '../support/fake_playback.dart';
import '../support/tv.dart' show loadTvFonts;
import '../support/viewports.dart' show withInput;

const _line = 'A line of dialogue long enough to matter\nand a second';

/// Captions exactly as they were drawn before they could be changed.
Widget _original(
  BuildContext context,
  Size box, {
  required bool lifted,
  required bool compact,
}) {
  final size = (box.height * 0.042).clamp(
    compact ? 12.0 : 16.0,
    compact ? 24.0 : 44.0,
  );
  final bottom = compact
      ? (box.height * 0.05).clamp(4.0, 16.0)
      : lifted
      ? 128.0 + context.overscan.bottom
      : (box.height * 0.08).clamp(16.0, 48.0);
  final side = compact ? 8.0 : 24.0;
  return Padding(
    padding: EdgeInsets.fromLTRB(side, 0, side, bottom),
    child: Align(
      alignment: Alignment.bottomCenter,
      child: Text.rich(
        TextSpan(
          text: _line,
          style: TextStyle(background: Paint()..color = OverlayColors.scrim),
        ),
        textAlign: TextAlign.center,
        style: context.type.body.copyWith(
          fontSize: size,
          height: 1.35,
          fontWeight: FontWeight.w500,
          letterSpacing: 0,
          color: OverlayColors.foreground,
          shadows: const [Shadow(blurRadius: 4, color: Color(0xCC000000))],
        ),
      ),
    ),
  );
}

void main() {
  setUpAll(loadTvFonts);

  Future<void> pump(
    WidgetTester tester,
    Size size, {
    InputMode input = InputMode.pointer,
    required Widget Function(BuildContext context) child,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildSentorrTheme(Brightness.dark, input: input),
        home: withInput((
          name: '',
          size: size,
          input: input,
        ), Builder(builder: child)),
      ),
    );
    await tester.pumpAndSettle();
  }

  late PlaybackSubtitles captions;
  Widget view(
    SubtitleStyle style, {
    bool lifted = false,
    bool compact = false,
    String text = _line,
  }) {
    final native = FakePlayback();
    native.state = native.state.copyWith(
      track: native.state.track.copyWith(
        subtitle: const SubtitleTrack('1', 'English', 'en'),
      ),
      subtitle: [text],
    );
    final player = Player(platformPlayer: native);
    captions = PlaybackSubtitles(player)..opened();
    addTearDown(captions.dispose);
    return CaptionsView(
      key: UniqueKey(),
      player: player,
      captions: captions,
      lifted: lifted,
      compact: compact,
      style: style,
    );
  }

  RichText rich(WidgetTester tester) =>
      tester.widget<RichText>(find.byType(RichText));
  double fontSize(WidgetTester tester) =>
      tester.widget<Text>(find.byType(Text)).style!.fontSize!;

  for (final (size, input, compact) in [
    (const Size(1920, 1080), InputMode.pointer, false),
    (const Size(1000, 700), InputMode.pointer, false),
    (const Size(852, 393), InputMode.touch, false),
    (const Size(393, 852), InputMode.touch, false),
    (const Size(960, 540), InputMode.remote, false),
    (const Size(480, 270), InputMode.pointer, true),
    (const Size(192, 108), InputMode.pointer, true),
  ]) {
    testWidgets('default captions are unchanged at $size', (tester) async {
      for (final lifted in [false, true]) {
        await pump(
          tester,
          size,
          input: input,
          child: (context) =>
              _original(context, size, lifted: lifted, compact: compact),
        );
        final rect = tester.getRect(find.byType(Text));
        final text = rich(tester).text;
        await pump(
          tester,
          size,
          input: input,
          child: (_) =>
              view(const SubtitleStyle(), lifted: lifted, compact: compact),
        );
        expect(tester.getRect(find.byType(Text)), rect);
        final now = rich(tester).text as TextSpan;
        expect(now.style, (text as TextSpan).style);
        final line = now.children!.single as TextSpan;
        expect(line.text, _line);
        expect(
          line.style!.background!.color.toARGB32(),
          OverlayColors.scrim.toARGB32(),
        );
      }
    });
  }

  testWidgets('size scales what follows the picture', (tester) async {
    const window = Size(1000, 700);
    await pump(tester, window, child: (_) => view(const SubtitleStyle()));
    final usual = fontSize(tester);
    await pump(
      tester,
      window,
      child: (_) => view(const SubtitleStyle(scale: 200)),
    );
    expect(fontSize(tester), closeTo(usual * 2, 0.001));
    await pump(
      tester,
      window,
      child: (_) => view(const SubtitleStyle(scale: 50)),
    );
    expect(fontSize(tester), closeTo(usual / 2, 0.001));
  });

  testWidgets('captions never fill a small picture', (tester) async {
    for (final size in [const Size(192, 108), const Size(480, 270)]) {
      await pump(
        tester,
        size,
        child: (_) => view(
          const SubtitleStyle(scale: 200, position: SubtitleStyle.highest),
          compact: true,
          text: 'Two short\nlines',
        ),
      );
      expect(fontSize(tester), inInclusiveRange(12, 24));
      final rect = tester.getRect(find.byType(Text));
      expect(rect.height, lessThan(size.height / 2));
      expect((Offset.zero & size).expandToInclude(rect), Offset.zero & size);
    }
  });

  testWidgets('raised captions clear the controls, edges and overscan', (
    tester,
  ) async {
    const size = Size(960, 540);
    Future<Rect> at(
      int position, {
      bool lifted = false,
      int scale = 100,
    }) async {
      await pump(
        tester,
        size,
        input: InputMode.remote,
        child: (_) => view(
          SubtitleStyle(position: position, scale: scale),
          lifted: lifted,
        ),
      );
      return tester.getRect(find.byType(Text));
    }

    final resting = await at(100);
    expect((await at(90)).bottom, closeTo(resting.bottom - 54, 0.001));
    // The controls lift only captions they would cover.
    final overControls = await at(100, lifted: true);
    expect((await at(95, lifted: true)).bottom, overControls.bottom);
    expect((await at(60, lifted: true)).bottom, (await at(60)).bottom);
    for (final position in [100, 75, SubtitleStyle.highest]) {
      final rect = await at(position, scale: 200);
      const safe = Rect.fromLTRB(48, 27, 912, 513);
      expect(safe.expandToInclude(rect), safe, reason: '$position');
    }
  });

  testWidgets('tall captions stay on screen rather than run off the top', (
    tester,
  ) async {
    const size = Size(393, 852);
    await pump(
      tester,
      size,
      input: InputMode.touch,
      child: (_) => view(
        const SubtitleStyle(scale: 200, position: SubtitleStyle.highest),
        text: List.filled(5, 'A fairly long line of dialogue').join('\n'),
      ),
    );
    final rect = tester.getRect(find.byType(Text));
    expect(rect.top, greaterThanOrEqualTo(8));
    expect(rect.bottom, lessThanOrEqualTo(size.height));
    expect(tester.takeException(), isNull);
  });

  testWidgets('outline and none drop the box but keep an edge or shadow', (
    tester,
  ) async {
    for (final background in [
      SubtitleBackground.outline,
      SubtitleBackground.none,
    ]) {
      await pump(
        tester,
        const Size(1000, 700),
        child: (_) => view(SubtitleStyle(background: background)),
      );
      final span = rich(tester).text as TextSpan;
      expect((span.children!.single as TextSpan).style?.background, isNull);
      expect(span.style!.shadows, isNotEmpty);
    }
  });
}
