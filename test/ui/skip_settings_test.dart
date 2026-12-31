import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/app/services.dart';
import 'package:sentorr/settings/models.dart';
import 'package:sentorr/settings/notifier.dart';
import 'package:sentorr/settings/repository.dart';
import 'package:sentorr/shared/net/net.dart';
import 'package:sentorr/shared/persistence/json_file_store.dart';
import 'package:sentorr/ui/pages/settings/sections/skip_group.dart';
import 'package:sentorr/ui/shared/theme/theme.dart';

class _MemorySettings extends SettingsRepository {
  _MemorySettings() : super(JsonFileStore(File('unused')));

  @override
  Future<void> save(AppSettings settings) async {}
}

void main() {
  Future<ProviderContainer> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(900, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final network = NetworkClient(http2: false, logging: false);
    addTearDown(network.close);
    final container = ProviderContainer(
      overrides: [
        networkClientProvider.overrideWithValue(network),
        initialSettingsProvider.overrideWithValue(const AppSettings()),
        settingsRepositoryProvider.overrideWithValue(_MemorySettings()),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: buildSentorrTheme(Brightness.dark),
          home: const Scaffold(body: SingleChildScrollView(child: SkipGroup())),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return container;
  }

  testWidgets('dragging a source by its handle reorders the sources', (
    tester,
  ) async {
    final container = await pump(tester);
    expect(find.text('1. File chapters'), findsOneWidget);
    final handle = find.byIcon(Icons.drag_indicator_rounded).last;
    final row = tester.getRect(find.text('1. File chapters'));
    final gesture = await tester.startGesture(tester.getCenter(handle));
    await tester.pump();
    // Lift IntroDB, third, above the first row.
    final distance = row.top - tester.getCenter(handle).dy - 40;
    for (var i = 0; i < 10; i++) {
      await gesture.moveBy(Offset(0, distance / 10));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await tester.pumpAndSettle();
    // Shown at once, saved once earlier saves finish.
    expect(find.text('1. IntroDB'), findsOneWidget);
    await container.read(settingsProvider.notifier).flushed;
    // TheIntroDB, hidden without a TMDB token, keeps its place.
    expect(container.read(settingsProvider).skip.order, [
      SkipSource.introDb,
      SkipSource.chapters,
      SkipSource.audio,
      SkipSource.video,
      SkipSource.theIntroDb,
    ]);
    expect(find.text('1. IntroDB'), findsOneWidget);
  });

  testWidgets('buttons move a source, except past the ends', (tester) async {
    final container = await pump(tester);
    await tester.tap(find.byTooltip('Move File chapters down'));
    await tester.pumpAndSettle();
    await container.read(settingsProvider.notifier).flushed;
    expect(
      container.read(settingsProvider).skip.order.first,
      isNot(SkipSource.chapters),
    );
    expect(find.text('2. File chapters'), findsOneWidget);
  });

  testWidgets('the order can be changed without dragging', (tester) async {
    final container = await pump(tester);
    final semantics = tester.ensureSemantics();
    final id = CustomSemanticsAction.getIdentifier(
      const CustomSemanticsAction(label: 'Trust Credits frames more'),
    );
    tester.semantics.performAction(
      find.semantics.byPredicate(
        (node) =>
            node.getSemanticsData().customSemanticsActionIds?.contains(id) ??
            false,
      ),
      SemanticsAction.customAction,
      args: id,
    );
    await tester.pumpAndSettle();
    await container.read(settingsProvider.notifier).flushed;
    expect(container.read(settingsProvider).skip.order[1], SkipSource.video);
    semantics.dispose();
  });
}
