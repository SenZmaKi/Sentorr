import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/app/services.dart';
import 'package:sentorr/imdb/models.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/ui/pages/player/next_peek.dart';
import 'package:sentorr/ui/shared/theme/theme.dart';
import 'package:sentorr/ui/components/skeleton.dart';
import 'package:sentorr/ui/pages/player/menu_rows.dart';
import 'package:sentorr/ui/components/cards/preview_card.dart';
import 'package:sentorr/ui/components/hover_preview.dart';
import 'package:sentorr/ui/pages/player/up_next_card.dart';
import 'package:sentorr/ui/shared/layout/adaptive.dart';

import '../support/fake_following.dart';
import '../support/fake_history.dart';
import '../support/fake_imdb.dart';
import '../support/fake_library.dart';
import '../support/fake_lists.dart';
import '../support/fake_sync.dart';

void main() {
  testWidgets(
    'pending next preview reserves its ready geometry and blocks premature skips',
    (tester) async {
      final ready = ValueNotifier(false);
      addTearDown(ready.dispose);
      var presses = 0;
      final item = PlaybackItem(
        title: ImdbTitle(id: 'episode', title: 'Episode name'),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: buildSentorrTheme(Brightness.dark),
          home: MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: Scaffold(
              body: Align(
                alignment: Alignment.bottomCenter,
                child: ValueListenableBuilder(
                  valueListenable: ready,
                  builder: (context, value, _) => QueueControl(
                    item: value ? item : null,
                    loading: !value,
                    onPressed: () => presses++,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(tester.getCenter(find.byType(QueueControl)));
      await tester.pump();
      expect(find.byType(Skeleton), findsWidgets);
      final before = tester.getRect(find.byType(PlayerMenuSurface));
      await tester.tap(find.byType(QueueControl));
      expect(presses, 0);
      ready.value = true;
      await tester.pump();
      expect(tester.getRect(find.byType(PlayerMenuSurface)), before);
      expect(find.text('Episode name'), findsOneWidget);
      await tester.tap(find.byType(QueueControl));
      expect(presses, 1);
      await mouse.removePointer();
    },
  );

  {
    const brightness = Brightness.dark;
    for (final previous in [true, false]) {
      testWidgets('$brightness previews previous=$previous', (tester) async {
        final item = PlaybackItem(
          title: ImdbTitle(id: 'episode', title: 'Episode name'),
          series: ImdbTitle(id: 'series', title: 'Series'),
          season: 1,
          episode: 2,
        );
        var presses = 0;
        await tester.pumpWidget(
          MaterialApp(
            theme: buildSentorrTheme(brightness),
            home: Scaffold(
              body: Align(
                alignment: Alignment.bottomCenter,
                child: QueueControl(
                  item: item,
                  previous: previous,
                  onPressed: () => presses++,
                ),
              ),
            ),
          ),
        );
        expect(find.text('Episode name'), findsNothing);
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: Offset.zero);
        await mouse.moveTo(tester.getCenter(find.byType(QueueControl)));
        await tester.pumpAndSettle();
        expect(find.text('Episode name'), findsOneWidget);
        expect(find.text('S1 E2'), findsOneWidget);
        expect(
          find.text(previous ? 'Previous · Shift+P' : 'Next · Shift+N'),
          findsOneWidget,
        );
        await tester.tap(find.byType(QueueControl));
        expect(presses, 1);
        await mouse.moveTo(Offset.zero);
        await tester.pumpAndSettle();
        expect(find.text('Episode name'), findsNothing);
        await mouse.removePointer();
      });
    }
  }

  testWidgets('Next says where it leads, shows it on remote focus, and stops '
      'loading when nothing follows', (tester) async {
    final semantics = tester.ensureSemantics();
    Future<void> show({PlaybackItem? item, bool loading = false}) =>
        tester.pumpWidget(
          AdaptiveScope(
            input: InputMode.remote,
            child: MaterialApp(
              theme: buildSentorrTheme(Brightness.dark),
              home: MediaQuery(
                data: const MediaQueryData(disableAnimations: true),
                child: Scaffold(
                  body: Align(
                    alignment: Alignment.bottomCenter,
                    child: QueueControl(
                      item: item,
                      loading: loading,
                      onPressed: () {},
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
    await show(item: PlaybackItem(title: fakeTitle(1)));
    expect(find.bySemanticsLabel(RegExp('Next.*Title 1')), findsOneWidget);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(find.text('Title 1'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await show(loading: true);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);
    await mouse.moveTo(tester.getCenter(find.byType(QueueControl)));
    await tester.pump();
    expect(find.byType(Skeleton), findsWidgets);
    await show();
    await tester.pump();
    expect(find.byType(Skeleton), findsNothing);
    semantics.dispose();
  });

  testWidgets('an Up next preview left open plays the item it shows', (
    tester,
  ) async {
    final items = [
      for (final n in [1, 2]) PlaybackItem(title: fakeTitle(n)),
    ];
    final next = ValueNotifier(items.first);
    addTearDown(next.dispose);
    final played = <PlaybackItem>[];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...watchListsOverrides(),
          ...followedSeriesOverrides(),
          ...libraryOverrides(),
          ...syncOverrides(),
          ...watchHistoryOverrides(),
          imdbRepositoryProvider.overrideWithValue(FakeImdbRepository()),
        ],
        child: AdaptiveScope(
          input: InputMode.touch,
          child: MaterialApp(
            theme: buildSentorrTheme(Brightness.dark),
            home: Scaffold(
              body: Center(
                child: ValueListenableBuilder(
                  valueListenable: next,
                  builder: (_, item, _) => UpNextCard(
                    item: item,
                    remaining: null,
                    onPlay: () => played.add(next.value),
                    onPlayItem: played.add,
                    onDismiss: () {},
                    onDock: () {},
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.longPress(find.byType(HoverPreviewTrigger));
    await tester.pumpAndSettle();
    next.value = items.last;
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(PreviewCard),
        matching: find.text('Play'),
      ),
    );
    await tester.pumpAndSettle();
    expect([for (final p in played) p.title.id], ['tt1']);
  });
}
