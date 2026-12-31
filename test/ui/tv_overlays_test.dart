import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/ui/components/adaptive_sheet.dart';
import 'package:sentorr/ui/components/buttons.dart';
import 'package:sentorr/ui/components/confirm_dialog.dart';
import 'package:sentorr/ui/components/inputs.dart';
import 'package:sentorr/ui/components/menu.dart';
import 'package:sentorr/ui/components/remote/remote.dart';
import 'package:sentorr/ui/components/select.dart';

import '../support/tv.dart';

SButton _button(String label, [VoidCallback? onTap]) =>
    SButton(label: label, onPressed: onTap ?? () {});

/// [middle] between two buttons, focused first.
Widget _page(Widget middle, {Widget? above, Widget? beside}) => Center(
  child: Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      above ?? _button('Above'),
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          InitialFocus(child: middle),
          ?beside,
        ],
      ),
      _button('Below'),
    ],
  ),
);

Future<void> _back(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await settleTv(tester);
}

void main() {
  group('a dialog', () {
    testWidgets('takes focus, keeps it, and gives it back', (tester) async {
      await pumpTv(
        tester,
        _page(
          Builder(
            builder: (context) => _button(
              'Open',
              () => showAdaptiveSheet<void>(
                context,
                builder: (_) => Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [_button('One'), _button('Two')],
                ),
              ),
            ),
          ),
        ),
      );
      await press(tester, Remote.select);
      expect(focusedLabel(), 'One');
      for (final key in Remote.directions) {
        await press(tester, key, times: 3);
        expect(focusedLabel(), anyOf('One', 'Two'));
      }
      await expectRemoteReachesAll(tester);
      await _back(tester);
      expect(find.text('One'), findsNothing);
      expect(focusedLabel(), 'Open');
    });

    testWidgets('confirming starts on the safe choice', (tester) async {
      for (final destructive in [true, false]) {
        bool? answer;
        await pumpTv(
          tester,
          Center(
            key: UniqueKey(),
            child: InitialFocus(
              child: Builder(
                builder: (context) => _button('Ask', () async {
                  answer = await confirm(
                    context,
                    title: 'Sure?',
                    message: 'It goes.',
                    confirmLabel: 'Do it',
                    destructive: destructive,
                  );
                }),
              ),
            ),
          ),
        );
        await press(tester, Remote.select);
        expect(focusedLabel(), destructive ? 'Cancel' : 'Do it');
        await press(tester, Remote.select);
        expect(answer, !destructive);
        expect(focusedLabel(), 'Ask');
      }
    });

    testWidgets('leaves focus nearby when it removed its opener', (
      tester,
    ) async {
      var gone = false;
      await pumpTv(
        tester,
        StatefulBuilder(
          builder: (context, setState) => _page(
            gone
                ? const SizedBox()
                : _button('Remove', () async {
                    if (await confirm(
                      context,
                      title: 'Remove?',
                      message: '',
                      confirmLabel: 'Remove it',
                    )) {
                      setState(() => gone = true);
                    }
                  }),
          ),
        ),
      );
      await press(tester, Remote.select);
      await press(tester, Remote.right);
      await press(tester, Remote.select);
      expect(find.text('Remove'), findsNothing);
      expect(focusedLabel(), anyOf('Above', 'Below'));
    });
  });

  group('a menu', () {
    testWidgets('opens on the current choice; Back closes only it', (
      tester,
    ) async {
      String? picked;
      await pumpTv(
        tester,
        _page(
          SizedBox(
            width: 200,
            child: SSelect<String>(
              options: const ['a', 'b', 'c'],
              selected: const {'b'},
              labelOf: (o) => o,
              onSelected: (o) => picked = o,
              semanticLabel: 'Letter',
            ),
          ),
        ),
      );
      await press(tester, Remote.select);
      expect(focusedLabel(), 'b');
      await press(tester, Remote.down, times: 3);
      expect(focusedLabel(), 'c');
      await _back(tester);
      expect(focusedLabel(), 'Letter: b');
      expect(picked, isNull);

      await press(tester, Remote.select);
      await press(tester, Remote.up);
      await press(tester, Remote.select);
      expect(picked, 'a');
      expect(focusedLabel(), 'Letter: b');
    });

    testWidgets('of many entries keeps the focused one in view', (
      tester,
    ) async {
      await pumpTv(
        tester,
        _page(
          ActionMenu(
            actions: [
              for (var i = 0; i < 20; i++)
                MenuAction('Entry $i', onPressed: () {}),
            ],
            builder: (_, menu) => _button('More', menu.open),
          ),
        ),
      );
      await press(tester, Remote.select);
      expect(focusedLabel(), 'Entry 0');
      await press(tester, Remote.down, times: 19);
      expect(focusedLabel(), 'Entry 19');
      expectFocusVisible();
      await _back(tester);
      expect(focusedLabel(), 'More');
    });
  });

  group('a text field', () {
    late TextEditingController text;
    late List<String> submitted;

    Future<void> pump(WidgetTester tester) async {
      text = TextEditingController(text: 'ab');
      addTearDown(text.dispose);
      submitted = [];
      await pumpTv(
        tester,
        _page(
          STextField(
            width: 200,
            controller: text,
            semanticLabel: 'Name',
            onSubmitted: submitted.add,
          ),
          beside: _button('Beside'),
        ),
      );
    }

    testWidgets('raises no keyboard until Select', (tester) async {
      await pump(tester);
      expect(focusedLabel(), 'Name');
      expect(tester.testTextInput.isVisible, isFalse);
      await press(tester, Remote.select);
      expect(tester.testTextInput.isVisible, isTrue);
      tester.testTextInput.enterText('abc');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await settleTv(tester);
      expect(submitted, ['abc']);
      expect(focusedLabel(), 'Name', reason: 'submitting keeps focus');
      expect(tester.testTextInput.isVisible, isFalse);
    });

    testWidgets('is never a trap, typing or not', (tester) async {
      await pump(tester);
      await expectRemoteReachesAll(tester);
      for (final (key, label) in [
        (Remote.up, 'Above'),
        (Remote.down, 'Below'),
      ]) {
        tester
            .widget<EditableText>(find.byType(EditableText))
            .focusNode
            .requestFocus();
        await settleTv(tester);
        await press(tester, Remote.select);
        await press(tester, key);
        expect(focusedLabel(), label);
        expect(tester.testTextInput.isVisible, isFalse);
      }
    });

    testWidgets('moves through what is typed before leaving it', (
      tester,
    ) async {
      await pump(tester);
      await press(tester, Remote.select);
      text.selection = const TextSelection.collapsed(offset: 1);
      await press(tester, Remote.right);
      expect(focusedLabel(), 'Name');
      expect(text.selection.extentOffset, 2);
      await press(tester, Remote.right);
      expect(focusedLabel(), 'Beside');
    });
  });
}
