import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/app/services.dart';
import 'package:sentorr/lists/models.dart';
import 'package:sentorr/lists/notifier.dart';
import 'package:sentorr/ui/components/cards/poster_card.dart';
import 'package:sentorr/ui/components/cards/preview_card.dart';
import 'package:sentorr/ui/components/cards/title_poster.dart';
import 'package:sentorr/ui/components/hover_preview.dart';
import 'package:sentorr/ui/shared/layout/adaptive.dart';
import 'package:sentorr/ui/shared/theme/theme.dart';

import '../support/fake_following.dart';
import '../support/fake_history.dart';
import '../support/fake_imdb.dart';
import '../support/fake_library.dart';
import '../support/fake_lists.dart';
import '../support/fake_sync.dart';

/// Acting on a title from its preview: the card, sheet, menus and
/// confirmations each outlive one another long enough to finish.
void main() {
  final title = fakeTitle(1);
  final other = fakeTitle(2);
  var opened = 0;

  Future<ProviderContainer> pump(
    WidgetTester tester, {
    InputMode input = InputMode.pointer,
    Size size = const Size(1200, 900),
    WatchStatus? status,
  }) async {
    opened = 0;
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final container = ProviderContainer(
      overrides: [
        ...watchListsOverrides([
          if (status != null)
            ListEntry(title: title, status: status, updatedAt: DateTime(2026)),
        ]),
        ...followedSeriesOverrides(),
        ...libraryOverrides(),
        ...syncOverrides(),
        ...watchHistoryOverrides(),
        imdbRepositoryProvider.overrideWithValue(FakeImdbRepository()),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: AdaptiveScope(
          input: input,
          child: MaterialApp(
            theme: buildSentorrTheme(Brightness.dark),
            home: Scaffold(
              body: ListView(
                children: [
                  const SizedBox(height: 200),
                  for (final t in [title, other])
                    Center(
                      child: SizedBox(
                        width: 160,
                        height: 320,
                        child: titlePoster(
                          t,
                          onOpen: () => opened++,
                          onPlay: () {},
                        ),
                      ),
                    ),
                  const SizedBox(height: 2000),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return container;
  }

  Finder inCard(Finder f) =>
      find.descendant(of: find.byType(PreviewCard), matching: f);

  Future<TestGesture> hover(WidgetTester tester) async {
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(
      tester.getCenter(find.byType(HoverPreviewTrigger).first),
    );
    await tester.pump(HoverPreview.delay * 2);
    await tester.pumpAndSettle();
    expect(find.byType(PreviewCard), findsOneWidget);
    return mouse;
  }

  testWidgets('a removal confirmed away from the card still happens', (
    tester,
  ) async {
    final c = await pump(tester, status: WatchStatus.planned);
    final mouse = await hover(tester);
    await tester.tap(inCard(find.byTooltip('Plan to watch')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove from lists'));
    await tester.pumpAndSettle();
    await mouse.moveTo(const Offset(2, 2));
    await tester.pump(const Duration(seconds: 2));
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(c.read(watchStatusProvider(title.id)), isNull);
    expect(find.byType(PreviewCard), findsNothing);
  });

  for (final (name, size) in [
    ('phone', const Size(390, 844)),
    ('tablet', const Size(834, 1112)),
  ]) {
    testWidgets('a $name preview keeps its list menu until a choice', (
      tester,
    ) async {
      final c = await pump(tester, input: InputMode.touch, size: size);
      await tester.longPress(find.byType(HoverPreviewTrigger).first);
      await tester.pumpAndSettle();
      await tester.tap(inCard(find.byTooltip('Add to list')));
      await tester.pumpAndSettle();
      expect(find.byType(PreviewCard), findsOneWidget);
      await tester.tap(find.text('Plan to watch'));
      await tester.pumpAndSettle();
      expect(c.read(watchStatusProvider(title.id)), WatchStatus.planned);
      expect(find.byType(PreviewCard), findsNothing);
      expect(tester.takeException(), isNull);
      expect(opened, 0);
    });
  }

  testWidgets('holding select opens the preview; a press opens the title', (
    tester,
  ) async {
    await pump(tester, input: InputMode.remote);
    Focus.of(tester.element(find.byType(HoverPreviewTrigger).first))
        .requestFocus();
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(opened, 1);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.select);
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.select);
    await tester.sendKeyRepeatEvent(LogicalKeyboardKey.select);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(find.byType(PreviewCard), findsOneWidget);
    expect(opened, 1);
  });

  testWidgets('scrolling over the card closes it and scrolls the page', (
    tester,
  ) async {
    await pump(tester);
    final mouse = await hover(tester);
    final at = tester.getCenter(find.byType(PreviewCard));
    await mouse.moveTo(at);
    await tester.sendEventToBinding(
      PointerScrollEvent(position: at, scrollDelta: const Offset(0, 120)),
    );
    await tester.pumpAndSettle();
    expect(find.byType(PreviewCard), findsNothing);
    final list = tester.state<ScrollableState>(find.byType(Scrollable).first);
    expect(list.position.pixels, 120);
  });

  testWidgets('Escape closes the card until the pointer leaves', (
    tester,
  ) async {
    await pump(tester);
    await hover(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(PreviewCard), findsNothing);
  });

  testWidgets('resting on a tile\'s own Play leaves its preview closed', (
    tester,
  ) async {
    // Tiles light up under the pointer as they do on desktop.
    FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.alwaysTraditional;
    addTearDown(
      () => FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.automatic,
    );
    await pump(tester);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    final play = find
        .descendant(
          of: find.byType(PosterCard).first,
          matching: find.byIcon(Icons.play_arrow_rounded),
        )
        .first;
    // The controls appear once the tile knows it is hovered.
    await mouse.moveTo(tester.getCenter(play) - const Offset(6, 0));
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }
    await mouse.moveTo(tester.getCenter(play));
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(PreviewCard), findsNothing);
  });

  testWidgets('a press on a card\'s switched-off action does not open it', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildSentorrTheme(Brightness.dark),
        home: Scaffold(
          body: SingleChildScrollView(
            child: PreviewCard(
              title: 'Card',
              artwork: const SizedBox(),
              facts: const [],
              primaryLabel: 'Not yet',
              onOpen: () => opened++,
            ),
          ),
        ),
      ),
    );
    opened = 0;
    await tester.tap(find.text('Not yet'));
    expect(opened, 0);
    await tester.tap(find.text('Card'));
    expect(opened, 1);
  });
}
