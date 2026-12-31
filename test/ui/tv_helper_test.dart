import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/ui/components/buttons.dart';
import 'package:sentorr/ui/components/remote/remote.dart';

import '../support/tv.dart';

SButton _button(String label) => SButton(label: label, onPressed: () {});

/// The page helper must fail for pages that do.
void main() {
  Future<String> failure(
    WidgetTester tester,
    Widget page, {
    String? ignoring,
  }) async {
    await pumpTv(tester, page);
    try {
      await expectRemoteReachesAll(tester, ignoring: (n) => n == ignoring);
    } on TestFailure catch (e) {
      return e.message!;
    }
    return 'passed';
  }

  testWidgets('passes a page that works', (tester) async {
    expect(
      await failure(tester, Column(children: [_button('A'), _button('B')])),
      'passed',
    );
  });

  /// Every press ends at the wall.
  Widget walled() => Column(
    children: [
      InitialFocus(child: _button('A')),
      Focus(
        canRequestFocus: false,
        onKeyEvent: (_, _) => KeyEventResult.handled,
        child: _button('Wall'),
      ),
      _button('Beyond'),
    ],
  );

  testWidgets('names a control out of reach', (tester) async {
    expect(await failure(tester, walled()), contains('Beyond'));
  });

  testWidgets('names a trap', (tester) async {
    expect(
      await failure(tester, walled(), ignoring: 'Beyond'),
      allOf(contains('trapped'), contains('Wall')),
    );
  });

  testWidgets('notices focus out of view', (tester) async {
    final page = Stack(
      clipBehavior: Clip.none,
      children: [
        InitialFocus(child: _button('A')),
        Positioned(left: 0, top: 700, child: _button('Below the screen')),
      ],
    );
    expect(await failure(tester, page), contains('outside'));
  });
}
