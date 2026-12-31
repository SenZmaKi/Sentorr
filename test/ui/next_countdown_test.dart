import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:sentorr/imdb/models.dart';
import 'package:sentorr/player/engine.dart';
import 'package:sentorr/player/local_controls.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/player/playback_controls.dart';
import 'package:sentorr/player/queue_builder.dart';
import 'package:sentorr/player/session.dart';
import 'package:sentorr/settings/models.dart';
import 'package:sentorr/app/services.dart';
import 'package:sentorr/skip/detection.dart';
import 'package:sentorr/skip/models.dart';
import 'package:sentorr/skip/provider.dart';
import 'package:sentorr/ui/pages/player/cancel_next.dart';
import 'package:sentorr/ui/pages/player/player_actions.dart';
import 'package:sentorr/ui/pages/player/player_ui.dart';
import 'package:sentorr/ui/pages/player/up_next_card.dart';
import 'package:sentorr/ui/pages/player/up_next_slot.dart';
import 'package:sentorr/ui/shared/theme/theme.dart';

import '../support/fake_playback.dart';

class _Playback extends FakePlayback {
  void at(int position, int duration) => state = state.copyWith(
    position: Duration(seconds: position),
    duration: Duration(seconds: duration),
  );
}

class _Engine implements PlaybackEngine {
  _Engine(this.player);
  @override
  final Player player;
  @override
  int get seekGeneration => 0;
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _Detection implements SkipDetection {
  @override
  final segments = ValueNotifier(const EpisodeSegments());
  @override
  bool get ready => true;
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _Actions implements PlayerActions {
  _Actions(this.controls);
  @override
  final PlaybackControls controls;
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// Credits from 100 s, with a scene at 595 s of 600 when [scene].
EpisodeSegments _credits({required bool scene}) => EpisodeSegments({
  SegmentKind.credits: const Segment(
    SegmentKind.credits,
    Duration(seconds: 100),
    null,
    SkipSource.introDb,
  ),
  if (scene)
    SegmentKind.postCredits: const Segment(
      SegmentKind.postCredits,
      Duration(seconds: 595),
      null,
      SkipSource.introDb,
    ),
});

void main() {
  final movies = [
    for (final id in ['tt1', 'tt2'])
      PlaybackItem(
        title: ImdbTitle(id: id, title: id),
      ),
  ];
  late _Playback playback;
  late _Detection detection;
  late PlayerUi ui;

  Future<void> pump(
    WidgetTester tester,
    Widget Function(PlaybackControls) child,
  ) async {
    playback = _Playback()..at(592, 600);
    detection = _Detection();
    ui = PlayerUi();
    addTearDown(ui.dispose);
    final engine = _Engine(Player(platformPlayer: playback));
    addTearDown(engine.player.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          initialSettingsProvider.overrideWithValue(const AppSettings()),
          skipDetectionProvider.overrideWithValue(detection),
        ],
        child: MaterialApp(
          theme: buildSentorrTheme(Brightness.dark),
          home: Scaffold(
            body: PlayerUiScope(
              ui: ui,
              child: Stack(
                children: [
                  child(LocalPlaybackControls(engine, PlayerSessionNotifier())),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  final pieces = <String, (Widget Function(PlaybackControls), Type)>{
    'the Up next card': (
      (controls) => UpNextSlot(
        actions: _Actions(controls),
        session: PlayerSession(
          request: PlayTitle(movies.first.title),
          queue: PlayQueue(
            items: movies,
            index: 0,
            kind: QueueKind.recommendations,
          ),
        ),
      ),
      UpNextCard,
    ),
    'its compact stand-in': (
      (controls) => CancelNext(controls: controls),
      CancelNextButton,
    ),
  };
  for (final MapEntry(key: name, value: (build, type)) in pieces.entries) {
    testWidgets('$name waits for a scene after the credits', (tester) async {
      await pump(tester, build);
      expect(find.byType(type), findsOneWidget);
      detection.segments.value = _credits(scene: true);
      await tester.pumpAndSettle();
      expect(find.byType(type), findsNothing);
      detection.segments.value = _credits(scene: false);
      await tester.pumpAndSettle();
      expect(find.byType(type), findsOneWidget);
    });
  }
}
