import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/ui/components/app_shell.dart';
import 'package:sentorr/ui/components/buttons.dart';
import 'package:sentorr/ui/components/cards/card_parts.dart';
import 'package:sentorr/ui/components/hero_frame.dart';
import 'package:sentorr/ui/components/navigation.dart';
import 'package:sentorr/ui/components/remote/remote.dart';
import 'package:sentorr/ui/components/side_nav.dart';
import 'package:sentorr/ui/shared/layout/adaptive.dart';
import 'package:sentorr/ui/shared/theme/theme.dart';

import '../support/tv.dart';

/// How large [finder] is painted against how large it is laid out.
double _painted(WidgetTester tester, Finder finder) {
  final box = tester.renderObject<RenderBox>(finder);
  return box.getTransformTo(null).getMaxScaleOnAxis();
}

void main() {
  testWidgets('a focused control lifts without moving its neighbours', (
    tester,
  ) async {
    await pumpTv(
      tester,
      Column(
        children: [
          InitialFocus(
            child: SButton(label: 'First', onPressed: () {}),
          ),
          SButton(label: 'Second', onPressed: () {}),
        ],
      ),
    );
    final second = tester.getRect(find.byType(SButton).last);
    expect(_painted(tester, find.text('First')), greaterThan(1.01));
    expect(_painted(tester, find.text('Second')), 1);
    await press(tester, Remote.down);
    expect(_painted(tester, find.text('First')), 1);
    expect(tester.getRect(find.byType(SButton).last), second);
  });

  testWidgets('and only rings with reduced motion', (tester) async {
    await pumpTv(
      tester,
      InitialFocus(
        child: SButton(label: 'First', onPressed: () {}),
      ),
      reduceMotion: true,
    );
    expect(focusedLabel(), 'First');
    expect(_painted(tester, find.text('First')), 1);
  });

  test('however large, a control stays within its reach', () {
    const style = SentorrFocusStyle.tenFoot;
    for (final size in [const Size(48, 48), const Size(800, 60)]) {
      final growth = size.longestSide * (style.scaleFor(size, 1) - 1) / 2;
      expect(growth + style.gap + style.ring, lessThanOrEqualTo(style.reach));
    }
  });

  testWidgets('text grows for the distance, and rows with it', (tester) async {
    late BuildContext context;
    await pumpTv(
      tester,
      Builder(
        builder: (c) {
          context = c;
          return const SizedBox();
        },
      ),
    );
    final scaler = MediaQuery.textScalerOf(context);
    double size(TextStyle style) => scaler.scale(style.fontSize!);
    expect(size(context.type.caption), greaterThanOrEqualTo(13.5));
    expect(size(context.type.body), greaterThan(18));
    expect(size(context.type.display), closeTo(48, 1));
    expect(CardLines(scaler).small, closeTo(23, 0.01));
    expect(context.density.control, 48);
    expect(context.overscan, const EdgeInsets.fromLTRB(48, 27, 48, 27));
  });

  testWidgets('a hero leaves the next row in sight', (tester) async {
    await pumpTv(
      tester,
      const SingleChildScrollView(
        child: Column(children: [HeroFrame(child: Text('Title'))]),
      ),
    );
    expect(
      tester.getSize(find.byType(HeroFrame)).height,
      lessThanOrEqualTo(tvSize.height * 0.6),
    );
  });

  testWidgets('rail labels fit, however large the text', (tester) async {
    await loadTvFonts();
    for (final scale in [1.0, 1.3, 2.0]) {
      await pumpTv(
        tester,
        ProviderScope(
          child: Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: TenFootTextScaler(TextScaler.linear(scale)),
              ),
              child: SideNav(current: AppDestination.home, onSelect: (_) {}),
            ),
          ),
        ),
      );
      for (final d in AppDestination.values) {
        final text = find.text(d.label);
        final item = tester.getRect(
          find.ancestor(of: text, matching: find.byType(RailNavItem)),
        );
        final drawn = tester.getRect(text);
        expect(item.expandToInclude(drawn), item, reason: '$d at $scale');
        // Whole, rather than cut to the room it was given.
        final paragraph = tester.renderObject<RenderParagraph>(
          find.descendant(of: text, matching: find.byType(RichText)),
        );
        expect(
          paragraph.size.width,
          greaterThanOrEqualTo(
            paragraph.getMaxIntrinsicWidth(double.infinity) - 0.01,
          ),
        );
      }
      // Pages keep most of the window.
      expect(tester.getSize(find.byType(SideNav)).width, lessThan(145));
      if (scale == 1) {
        final downloads = tester.getRect(find.text('Downloads'));
        expect(downloads.height, greaterThan(15), reason: 'not shrunk');
      }
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('other inputs keep their sizes, ring and tree', (tester) async {
    for (final input in [InputMode.touch, InputMode.pointer]) {
      late BuildContext context;
      await tester.pumpWidget(
        MaterialApp(
          theme: buildSentorrTheme(Brightness.dark, input: input),
          builder: (_, child) => AdaptiveScope(
            input: input,
            child: RemoteHost(child: child!),
          ),
          home: Builder(
            builder: (c) {
              context = c;
              return SButton(label: 'Button', onPressed: () {});
            },
          ),
        ),
      );
      expect(MediaQuery.textScalerOf(context).scale(10), 10);
      expect(context.type.headline.fontSize, 32);
      expect(context.overscan, EdgeInsets.zero);
      expect(context.focusStyle.lifts, isFalse);
      expect(context.focusStyle.ring, 2);
    }
  });
}
