import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/ui/components/error_toasts.dart';
import 'package:sentorr/ui/pages/settings/limit_field.dart';
import 'package:sentorr/ui/pages/settings/settings_controls.dart';
import 'package:sentorr/ui/pages/settings/settings_validation.dart';
import 'package:sentorr/ui/pages/settings/text_setting_field.dart';
import 'package:sentorr/ui/shared/theme/theme.dart';

void main() {
  testWidgets('an invalid device name stays to be fixed, and is not saved', (
    tester,
  ) async {
    final saved = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: buildSentorrTheme(Brightness.dark),
        builder: (context, child) => ErrorToasts(child: child!),
        home: Scaffold(
          body: TextSettingField(
            value: 'Living room',
            semanticLabel: 'Device name',
            validator: validateDeviceName,
            onSubmitted: saved.add,
          ),
        ),
      ),
    );
    await tester.enterText(find.byType(TextField), '   ');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(saved, isEmpty);
    expect(find.text('Living room'), findsNothing);
    expect(find.text('Enter a device name.'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.enterText(find.byType(TextField), ' Bedroom ');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(saved, everyElement('Bedroom'));
    expect(saved, isNotEmpty);
  });

  for (final brightness in Brightness.values) {
    for (final submit in [true, false]) {
      testWidgets('unbounded number rejects below minimum on '
          '${submit ? 'submit' : 'blur'} in ${brightness.name}', (
        tester,
      ) async {
        final saved = <int>[];
        await tester.pumpWidget(
          MaterialApp(
            theme: buildSentorrTheme(brightness),
            builder: (context, child) => ErrorToasts(child: child!),
            home: Scaffold(
              body: NumberField(
                value: 60,
                min: 1,
                unit: 'MiB',
                semanticLabel: 'Buffer size ${brightness.name} $submit',
                onSubmitted: saved.add,
              ),
            ),
          ),
        );
        await tester.enterText(find.byType(TextField), '0');
        if (submit) {
          await tester.testTextInput.receiveAction(TextInputAction.done);
        } else {
          FocusManager.instance.primaryFocus!.unfocus();
        }
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(saved, isEmpty);
        expect(find.text('0'), findsOneWidget, reason: 'left to be fixed');
        expect(find.text('Enter at least 1 MiB.'), findsOneWidget);
        await tester.enterText(find.byType(TextField), '70');
        await tester.pump();
        expect(find.text('Enter at least 1 MiB.'), findsNothing);
        await tester.testTextInput.receiveAction(TextInputAction.done);
        expect(saved, contains(70));
      });
    }
  }

  testWidgets('number preserves unbounded values and restores blank input', (
    tester,
  ) async {
    final saved = <int>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: buildSentorrTheme(Brightness.dark),
        home: Scaffold(
          body: NumberField(
            value: 60,
            min: 1,
            unit: 'MiB',
            semanticLabel: 'Buffer size',
            onSubmitted: saved.add,
          ),
        ),
      ),
    );
    await tester.enterText(find.byType(TextField), '1000');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(saved, everyElement(1000));
    saved.clear();
    await tester.enterText(find.byType(TextField), '');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(saved, isEmpty);
    expect(find.text('60'), findsOneWidget);
  });

  testWidgets('bounded number rejects both limits', (tester) async {
    final saved = <int>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: buildSentorrTheme(Brightness.dark),
        home: Scaffold(
          body: NumberField(
            value: 60,
            min: 5,
            max: 600,
            unit: 'seconds',
            semanticLabel: 'Timeout',
            onSubmitted: saved.add,
          ),
        ),
      ),
    );
    for (final input in [
      '0',
      '999',
      '-1',
      '1.5',
      'abc',
      '999999999999999999999999999',
    ]) {
      saved.clear();
      await tester.enterText(find.byType(TextField), input);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(saved, isEmpty);
      expect(find.text(input), findsOneWidget);
      expect(find.textContaining('Enter '), findsOneWidget);
    }
    expect(tester.takeException(), isNull);
  });

  group('a limit', () {
    Future<void> pump(
      WidgetTester tester,
      List<int> saved, {
      int value = 250,
      Future<bool> Function(int)? allow,
    }) => tester.pumpWidget(
      MaterialApp(
        theme: buildSentorrTheme(Brightness.dark),
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => LimitField(
              value: value,
              presets: const {0: 'Off', 250: '250 GB'},
              example: 300,
              min: 1,
              unit: 'GB',
              semanticLabel: 'Space',
              allow: allow,
              onChanged: (n) => setState(() {
                saved.add(n);
                value = n;
              }),
            ),
          ),
        ),
      ),
    );

    Future<void> pick(WidgetTester tester, String from, String to) async {
      await tester.tap(find.text(from).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text(to).last);
      await tester.pumpAndSettle();
    }

    testWidgets('changes only once a custom number is entered', (tester) async {
      final saved = <int>[];
      await pump(tester, saved);
      await pick(tester, '250 GB', 'Custom');
      expect(saved, isEmpty);
      expect(find.text('250'), findsOneWidget, reason: 'starts where it is');
      await tester.enterText(find.byType(TextField), '300');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(saved, [300]);
    });

    testWidgets('has no number to start from at a named value', (tester) async {
      final saved = <int>[];
      await pump(tester, saved, value: 0);
      await pick(tester, 'Off', 'Custom');
      expect(saved, isEmpty);
      expect(find.text('e.g. 300'), findsOneWidget);
    });

    testWidgets('stays as it was when a change is not allowed', (tester) async {
      final saved = <int>[], asked = <int>[];
      await pump(
        tester,
        saved,
        allow: (n) async {
          asked.add(n);
          return false;
        },
      );
      await pick(tester, '250 GB', 'Off');
      await pick(tester, '250 GB', 'Custom');
      await tester.enterText(find.byType(TextField), '10');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(asked, [0, 10]);
      expect(saved, isEmpty);
      expect(find.text('250'), findsOneWidget);
    });
  });

  testWidgets('touching elsewhere saves what was typed', (tester) async {
    final saved = <int>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: buildSentorrTheme(Brightness.dark),
        home: Scaffold(
          body: Column(
            children: [
              NumberField(
                value: 60,
                unit: 's',
                semanticLabel: 'Timeout',
                onSubmitted: saved.add,
              ),
              const Text('elsewhere'),
            ],
          ),
        ),
      ),
    );
    await tester.enterText(find.byType(TextField), '45');
    await tester.tap(find.text('elsewhere'), warnIfMissed: false);
    await tester.pump();
    expect(saved, [45]);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));
}
