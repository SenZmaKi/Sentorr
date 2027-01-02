import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/sync/commands/sender.dart';
import 'package:sentorr/sync/live/peer_topics.dart';
import 'package:sentorr/sync/live/publisher.dart';
import 'package:sentorr/sync/session/device_info.dart';
import 'package:sentorr/sync/typing/field_host.dart';
import 'package:sentorr/sync/typing/shared_field.dart';
import 'package:sentorr/sync/typing/typing_offer.dart';
import 'package:sentorr/ui/components/inputs.dart';
import 'package:sentorr/ui/components/typing/typing_bar.dart';
import 'package:sentorr/ui/shared/layout/adaptive.dart';
import 'package:sentorr/ui/shared/theme/theme.dart';

import '../../support/fake_sync.dart';
import '../../support/linked_devices.dart';

/// Shows one of the two devices: they would share one focus.
Future<void> _show(
  WidgetTester tester,
  ProviderContainer container,
  InputMode input,
  Widget child,
) => tester.pumpWidget(
  UncontrolledProviderScope(
    container: container,
    child: MaterialApp(
      theme: buildSentorrTheme(Brightness.dark, input: input),
      builder: (_, child) => AdaptiveScope(input: input, child: child!),
      home: Scaffold(body: child),
    ),
  ),
);

/// A field on the TV, without the TV.
class _Field implements TypingTarget {
  _Field(this._host);
  final FieldHost _host;
  String text = '';
  int submits = 0;

  void say(String value) {
    text = value;
    _host.changed(this);
  }

  @override
  SharedField describe(String id) =>
      SharedField(id: id, label: 'Search movies', text: text, searches: true);
  @override
  void type(String text) => say(text);
  @override
  void submit() => submits++;
}

void main() {
  const shown = Duration(seconds: 1);

  void testTyping(
    String name,
    Future<void> Function(WidgetTester tester, LinkedDevices d) run,
  ) => testWidgets(name, (tester) async {
    final d = LinkedDevices(
      tester,
      onPhone: syncOverrides(),
      onTv: [hardToTypeOnProvider.overrideWithValue(() => true)],
    );
    d.tv.container.read(fieldHostProvider);
    d.tv.container
        .read(livePublisherProvider)
        .publish(
          deviceInfoTopic,
          const DeviceInfo(name: 'Living room TV', kind: DeviceKind.tv),
        );
    d.connect();
    await d.pass(settle);
    await run(tester, d);
    await tester.pumpWidget(const SizedBox());
    await d.pass(shown);
    d.dispose();
  });

  group('the phone', () {
    final bar = find.text('Type here');
    final keyboard = find.byType(EditableText);

    void testPhone(
      String name,
      Future<void> Function(WidgetTester tester, LinkedDevices d, _Field field)
      run,
    ) => testTyping(name, (tester, d) async {
      await _show(
        tester,
        d.phone.container,
        InputMode.touch,
        const TypingBarHost(child: SizedBox()),
      );
      await run(tester, d, _Field(d.tv.container.read(fieldHostProvider)));
    });

    Future<void> open(WidgetTester tester, LinkedDevices d, _Field on) async {
      on._host.focused(on);
      await d.pass(shown);
      await tester.tap(bar);
      await d.pass(shown);
    }

    String typed(WidgetTester tester) =>
        tester.widget<EditableText>(keyboard).controller.text;

    testPhone('types on the TV as it is typed on', (tester, d, field) async {
      expect(bar, findsNothing);
      await open(tester, d, field);
      expect(find.text('Typing on Living room TV'), findsOneWidget);
      await tester.enterText(keyboard, 'night');
      await d.pass(shown);
      expect(field.text, 'night');
      expect(field.submits, 0);

      await tester.tap(find.text('Search'));
      await d.pass(shown);
      expect(field.submits, 1);
      expect(keyboard, findsNothing);
    });

    testPhone('is not offered fields passed over', (tester, d, field) async {
      field._host.focused(field);
      await d.pass(const Duration(milliseconds: 250));
      field._host.left(field);
      await d.pass(shown);
      expect(bar, findsNothing);
    });

    testPhone('shows what the TV has', (tester, d, field) async {
      field.text = 'dead';
      await open(tester, d, field);
      expect(typed(tester), 'dead');
      field.say('deadly');
      await d.pass(shown);
      expect(typed(tester), 'deadly');
    });

    testPhone('puts its keyboard away when the TV leaves the field', (
      tester,
      d,
      field,
    ) async {
      await open(tester, d, field);
      expect(keyboard, findsOneWidget);
      field._host.left(field);
      await d.pass(shown);
      expect(keyboard, findsNothing);
      expect(bar, findsNothing);
    });

    testPhone('keeps typing through a lost link', (tester, d, field) async {
      await open(tester, d, field);
      await d.phone.hub.links['tv']!.close();
      await tester.enterText(keyboard, 'night');
      await d.pass(const Duration(seconds: 2));
      expect(field.text, isEmpty);
      d.connect();
      await d.pass(shown);
      expect(field.text, 'night');
      expect(typed(tester), 'night');

      await d.phone.hub.links['tv']!.close();
      await d.pass(const Duration(seconds: 11));
      expect(keyboard, findsNothing);
    });
  });

  group('the TV', () {
    final text = TextEditingController(), focus = FocusNode();
    final changes = <String>[], submitted = <String>[];

    Future<void> showField(
      WidgetTester tester,
      LinkedDevices d, {
      bool obscured = false,
      List<TextInputFormatter>? formatters,
    }) async {
      changes.clear();
      submitted.clear();
      await _show(
        tester,
        d.tv.container,
        InputMode.remote,
        STextField(
          controller: text,
          focusNode: focus,
          hint: 'Search movies',
          textInputAction: TextInputAction.search,
          obscureText: obscured,
          inputFormatters: formatters,
          onChanged: changes.add,
          onSubmitted: submitted.add,
        ),
      );
      focus.requestFocus();
      await d.pass(shown);
    }

    RemoteTyping typing(LinkedDevices d) => RemoteTyping(
      d.phone.container.read(commandSenderProvider),
      d.phone.container.read(typingOfferProvider)!,
    );

    testTyping('takes text as from its own keyboard', (tester, d) async {
      text.clear();
      await showField(
        tester,
        d,
        formatters: [FilteringTextInputFormatter.deny('!')],
      );
      final phone = typing(d);
      final result = phone.type('night!');
      await d.pass(shown);
      expect((await result).isDone, isTrue);
      expect(text.text, 'night');
      expect(changes, ['night']);
      expect(d.phone.container.read(typingOfferProvider)!.field.text, 'night');
      final submit = phone.submit('nights');
      await d.pass(shown);
      await submit;
      expect(submitted, ['nights']);
      expect(focus.hasFocus, isTrue);

      focus.unfocus();
      await d.pass(shown);
      expect(d.phone.container.read(typingOfferProvider), isNull);
      final late = phone.type('too late');
      await d.pass(shown);
      expect((await late).status, CommandStatus.refused);
      expect(text.text, 'nights');
    });

    testTyping('never tells what a password is', (tester, d) async {
      text.text = 'secret';
      await showField(tester, d, obscured: true);
      final heard = d.phone.container.read(peerTopicsProvider)['tv']!;
      expect(heard[sharedFieldTopic.name]!['obscured'], isTrue);
      expect('$heard', isNot(contains('secret')));
    });
  });
}
