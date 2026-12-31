import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/ui/components/app_shell.dart';
import 'package:sentorr/ui/components/hero_frame.dart';
import 'package:sentorr/ui/components/navigation.dart';
import 'package:sentorr/ui/components/side_nav.dart';
import 'package:sentorr/ui/shared/layout/adaptive.dart';

import '../support/tv.dart';

void main() {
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
}
