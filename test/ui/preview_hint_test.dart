import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/shared/persistence/json_file_store.dart';
import 'package:sentorr/ui/components/hover_preview.dart';
import 'package:sentorr/ui/components/preview_hint.dart';
import 'package:sentorr/ui/shared/layout/adaptive.dart';
import 'package:sentorr/ui/shared/theme/theme.dart';

class _MemoryStore extends JsonFileStore {
  _MemoryStore() : super(File('unused'));
  Map<String, dynamic>? value;

  @override
  Future<Map<String, dynamic>?> read() async => value;

  @override
  Future<void> write(Map<String, dynamic> value) async => this.value = value;
}

void main() {
  final hint = find.textContaining('Hold a poster');

  Future<void> pump(
    WidgetTester tester,
    _MemoryStore store, {
    InputMode input = InputMode.touch,
    bool enabled = true,
  }) async {
    // A new launch each time.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      ProviderScope(
        overrides: [previewHintStoreProvider.overrideWithValue(store)],
        child: AdaptiveScope(
          input: input,
          child: MaterialApp(
            theme: buildSentorrTheme(Brightness.dark),
            home: Scaffold(
              body: PreviewHintHost(
                enabled: enabled,
                child: Center(
                  child: HoverPreview(
                    preview: (_) => const Text('Card'),
                    child: const SizedBox(
                      width: 100,
                      height: 150,
                      child: ColoredBox(color: Color(0xff336699)),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('shows once on touch, then goes by itself', (tester) async {
    final store = _MemoryStore();
    await pump(tester, store);
    expect(hint, findsOneWidget);
    await tester.pump(PreviewHintHost.stay);
    await tester.pumpAndSettle();
    expect(hint, findsNothing);
    await pump(tester, store);
    expect(hint, findsNothing);
  });

  testWidgets('never shows with a mouse, and waits under the player', (
    tester,
  ) async {
    final store = _MemoryStore();
    await pump(tester, store, input: InputMode.pointer);
    expect(hint, findsNothing);
    await pump(tester, store, enabled: false);
    expect(hint, findsNothing);
    expect(store.value, isNull);
    await pump(tester, store);
    expect(hint, findsOneWidget);
    await tester.tap(find.byTooltip('Dismiss'));
    await tester.pumpAndSettle();
    expect(hint, findsNothing);
  });

  testWidgets('someone who holds a poster never needs it', (tester) async {
    final store = _MemoryStore();
    await pump(tester, store, enabled: false);
    await tester.longPress(find.byType(HoverPreview));
    await tester.pumpAndSettle();
    expect(find.text('Card'), findsOneWidget);
    expect(store.value, {'done': true});
    await pump(tester, store);
    expect(hint, findsNothing);
  });
}
