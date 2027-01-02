import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/app/services.dart';
import 'package:sentorr/imdb/models.dart';
import 'package:sentorr/player/engine.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/player/playback_controls.dart';
import 'package:sentorr/player/queue_builder.dart';
import 'package:sentorr/player/session.dart';
import 'package:sentorr/settings/models.dart';
import 'package:sentorr/shared/net/net.dart';
import 'package:sentorr/skip/provider.dart';
import 'package:sentorr/ui/pages/player/elsewhere_stage.dart';
import 'package:sentorr/ui/pages/player/player_page.dart';
import 'package:sentorr/ui/pages/player/player_ui.dart';
import 'package:sentorr/ui/pages/player/reviews_panel.dart';
import 'package:sentorr/ui/shared/layout/adaptive.dart';
import 'package:sentorr/ui/shared/player_view.dart';
import 'package:sentorr/ui/shared/theme/theme.dart';

import '../support/fake_controls.dart';
import '../support/fake_following.dart';
import '../support/fake_history.dart';
import '../support/fake_imdb.dart';
import '../support/fake_library.dart';
import '../support/fake_lists.dart';
import '../support/fake_sync.dart';

const _desktop = Size(1280, 720), _phone = Size(390, 844);

final _show = fakeTitle(100, series: true);
final _episodes = [
  for (var i = 1; i <= 3; i++)
    PlaybackItem(title: fakeTitle(i), series: _show, season: 1, episode: i),
];

/// Counts what is fetched, and leaves [unreviewed] titles without reviews.
class _Imdb extends FakeImdbRepository {
  _Imdb(this.unreviewed)
    : super(trending: [_show, for (final e in _episodes) e.title]);

  final Set<String> unreviewed;
  final asked = <String>[];

  @override
  Future<ImdbPage<ImdbReview>> getReviews(
    String id, {
    int limit = 20,
    String? cursor,
    bool hideSpoilers = true,
    bool refresh = false,
    CancelToken? cancelToken,
  }) async {
    asked.add(id);
    return unreviewed.contains(id)
        ? ImdbPage(items: const [])
        : ImdbPage(
            items: [
              ...(await super.getReviews(id, hideSpoilers: hideSpoilers)).items,
              ImdbReview(
                id: 'long',
                title: 'At length',
                content: 'Every scene earns its place. ' * 60,
              ),
            ],
          );
  }
}

/// Reviews of what is playing, read while it plays.
void main() {
  late FakeControls controls;
  late ProviderContainer container;
  late _Imdb imdb;

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> open(
    WidgetTester tester, {
    Size size = _desktop,
    InputMode input = InputMode.pointer,
    Set<String> unreviewed = const {},
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    imdb = _Imdb(unreviewed);
    controls = FakeControls(
      PlayerSession(
        request: PlayTitle(_show),
        queue: PlayQueue(items: _episodes, index: 0, kind: QueueKind.episodes),
      ),
    );
    final network = NetworkClient(http2: false, logging: false);
    addTearDown(network.close);
    container = ProviderContainer(
      overrides: [
        ...watchListsOverrides(),
        ...followedSeriesOverrides(),
        ...syncOverrides(),
        ...libraryOverrides(),
        ...watchHistoryOverrides(),
        imdbRepositoryProvider.overrideWithValue(imdb),
        initialSettingsProvider.overrideWithValue(const AppSettings()),
        networkClientProvider.overrideWithValue(network),
        playbackControlsProvider.overrideWithValue(controls),
        playbackEngineProvider.overrideWith(
          (ref) => throw StateError('an engine was asked for'),
        ),
        skipDetectionProvider.overrideWith(
          (ref) => throw StateError('skip detection was asked for'),
        ),
      ],
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: AdaptiveScope(
          input: input,
          child: MaterialApp(
            theme: buildSentorrTheme(Brightness.dark),
            home: const Scaffold(body: PlayerPage()),
          ),
        ),
      ),
    );
    await settle(tester);
  }

  /// Unmounts the page before its timers are checked for.
  Future<void> close(WidgetTester tester) async {
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    container.dispose();
    await tester.pump(const Duration(minutes: 1));
  }

  PlayerPanel panel(WidgetTester tester) =>
      tester.widget<PlayerUiScope>(find.byType(PlayerUiScope)).notifier!.panel;

  Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyEvent(key);
    await settle(tester);
  }

  testWidgets('reviews open beside playback, and Escape only closes them', (
    tester,
  ) async {
    await open(tester);
    expect(imdb.asked, isEmpty, reason: 'fetched for a viewer not looking');
    await tester.tap(find.byTooltip('Reviews (e)'));
    await settle(tester);
    expect(find.text('Gripping'), findsOneWidget);
    expect(find.text('That ending'), findsNothing);
    await tester.tap(find.text('Show spoilers'));
    await settle(tester);
    expect(find.text('That ending'), findsOneWidget);

    await press(tester, LogicalKeyboardKey.escape);
    expect(panel(tester), PlayerPanel.none);
    expect(container.read(playerViewProvider), PlayerView.full);
    await close(tester);
  });

  testWidgets('a long review opens in place', (tester) async {
    await open(tester);
    await press(tester, LogicalKeyboardKey.keyE);
    await tester.tap(find.text('Read more'));
    await settle(tester);
    expect(find.text('Show less'), findsOneWidget);
    expect(panel(tester), PlayerPanel.reviews);
    await close(tester);
  });

  testWidgets('the show’s reviews stand in for an episode without any', (
    tester,
  ) async {
    await open(tester, unreviewed: {_episodes.first.id});
    await press(tester, LogicalKeyboardKey.keyE);
    expect(imdb.asked, contains(_show.id));
    expect(find.text('Gripping'), findsOneWidget);
    await tester.tap(find.text('This episode'));
    await settle(tester);
    expect(find.text('No reviews yet.'), findsOneWidget);
    await close(tester);
  });

  testWidgets('the next item brings its own reviews', (tester) async {
    await open(tester);
    await press(tester, LogicalKeyboardKey.keyE);
    controls.session.value = PlayerSession(
      request: PlayTitle(_show),
      queue: PlayQueue(items: _episodes, index: 1, kind: QueueKind.episodes),
    );
    await settle(tester);
    expect(imdb.asked, contains(_episodes[1].id));
    expect(panel(tester), PlayerPanel.reviews);
    await close(tester);
  });

  testWidgets('on an upright phone the picture clears the reviews', (
    tester,
  ) async {
    await open(tester, size: _phone, input: InputMode.touch);
    await tester.tap(find.byTooltip('More'));
    await settle(tester);
    await tester.tap(find.text('Reviews'));
    await settle(tester);
    final stage = tester.getRect(find.byType(ElsewhereStage));
    final sheet = tester.getRect(find.byType(ReviewsPanel));
    expect(stage.bottom, lessThanOrEqualTo(sheet.top));
    expect(stage.height, greaterThan(200));
    await tester.tap(find.byTooltip('Close'));
    await settle(tester);
    expect(tester.getSize(find.byType(ElsewhereStage)), _phone);
    await close(tester);
  });
}
