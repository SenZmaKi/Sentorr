import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/imdb/models.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/player/sleep_timer.dart';
import 'package:sentorr/player/stream/torrent_playback.dart';
import 'package:sentorr/torrents/models.dart';
import 'package:sentorr/torrents/resolution_models.dart';
import 'package:sentorr/ui/components/progress_track.dart';
import 'package:sentorr/ui/pages/player/cancel_next.dart';
import 'package:sentorr/ui/pages/player/end_screen.dart';
import 'package:sentorr/ui/pages/player/next_peek.dart';
import 'package:sentorr/ui/pages/player/player_actions.dart';
import 'package:sentorr/ui/pages/player/player_ending.dart';
import 'package:sentorr/ui/pages/player/player_input.dart';
import 'package:sentorr/ui/pages/player/player_ui.dart';
import 'package:sentorr/ui/pages/player/seek_bar.dart';
import 'package:sentorr/ui/pages/player/switching_prompt.dart';
import 'package:sentorr/ui/pages/player/torrents_panel.dart';
import 'package:sentorr/ui/pages/player/up_next_card.dart';
import 'package:sentorr/ui/pages/player/volume_control.dart';
import 'package:sentorr/player/torrent_search.dart';
import 'package:sentorr/ui/shared/theme/theme.dart';

import '../support/fake_library.dart';
import '../support/fake_torrents.dart';

class _Actions implements PlayerActions {
  @override
  final ui = PlayerUi();
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

TorrentCandidate _candidate(int id) => TorrentCandidate(
  release: fakeRelease(id),
  score: 1,
  qualityScore: 1,
  availabilityScore: 1,
  sizeScore: 1,
  requiresFileSelection: false,
);

Widget _app(Widget child) => MaterialApp(
  theme: buildSentorrTheme(Brightness.dark),
  home: Scaffold(body: Center(child: child)),
);

final _item = PlaybackItem(
  title: ImdbTitle(id: 'tt1', title: 'Episode name'),
  series: ImdbTitle(id: 'tt9', title: 'Series'),
  season: 1,
  episode: 4,
);

void main() {
  testWidgets('a scrub the system cancels does not seek', (tester) async {
    final seeks = <Duration>[];
    await tester.pumpWidget(
      _app(
        SizedBox(
          width: 400,
          child: SeekBar(
            position: const Duration(minutes: 1),
            duration: const Duration(minutes: 10),
            downloaded: const [],
            onSeek: seeks.add,
          ),
        ),
      ),
    );
    final start = tester.getCenter(find.byType(SeekBar));
    final cancelled = await tester.startGesture(start);
    await cancelled.moveBy(const Offset(60, 0));
    await cancelled.moveBy(const Offset(40, 0));
    await tester.pump();
    await cancelled.cancel();
    await tester.pump();
    expect(seeks, isEmpty);
    final released = await tester.startGesture(start);
    await released.moveBy(const Offset(60, 0));
    await released.moveBy(const Offset(40, 0));
    await released.up();
    await tester.pump();
    expect(seeks, hasLength(1));
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('the thumb stays on a seek that is still loading', (
    tester,
  ) async {
    var loading = true;
    await tester.pumpWidget(
      _app(
        SizedBox(
          width: 400,
          child: SeekBar(
            position: Duration.zero,
            duration: const Duration(minutes: 10),
            downloaded: const [],
            seeking: () => loading,
            onSeek: (_) {},
          ),
        ),
      ),
    );
    String at() =>
        tester.getSemantics(find.bySemanticsLabel('Seek').first).value;
    final semantics = tester.ensureSemantics();
    await tester.tapAt(tester.getCenter(find.byType(SeekBar)));
    await tester.pump(const Duration(seconds: 5));
    expect(at(), '5:00');
    loading = false;
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect(at(), '0:00');
    semantics.dispose();
  });

  testWidgets('docked, the player takes neither keys nor focus', (
    tester,
  ) async {
    final focus = FocusNode();
    addTearDown(focus.dispose);
    final actions = _Actions();
    addTearDown(actions.ui.dispose);
    var expanded = 0;
    Widget player({required bool enabled}) => _app(
      PlayerShortcuts(
        enabled: enabled,
        actions: actions,
        focusNode: focus,
        child: TextButton(
          onPressed: () => expanded++,
          child: const Text('Expand'),
        ),
      ),
    );
    await tester.pumpWidget(player(enabled: true));
    await tester.pump();
    expect(focus.hasPrimaryFocus, isTrue);
    await tester.pumpWidget(player(enabled: false));
    await tester.pump();
    expect(focus.hasPrimaryFocus, isFalse);
    // Its controls are still where focus can go.
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(focus.hasFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
    expect(actions.ui.panel, PlayerPanel.none);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(expanded, 1);
  });

  testWidgets('focused controls stay up longer before hiding', (tester) async {
    final ui = PlayerUi()..playing = true;
    addTearDown(ui.dispose);
    ui.barsFocused = true;
    await tester.pump(PlayerMetrics.idle * 2);
    expect(ui.controlsVisible, isTrue);
    await tester.pump(PlayerMetrics.idleFocused);
    expect(ui.controlsVisible, isFalse);
  });

  test('nothing promises a next item the sleep timer will stop', () {
    bool advances({SleepTimer? sleep, bool dismissed = false}) =>
        advancesOnItsOwn(
          autoPlayNext: true,
          dismissed: dismissed,
          sleep: sleep,
        );
    expect(advances(), isTrue);
    expect(advances(sleep: const SleepTimer.endOfItem()), isFalse);
    expect(advances(dismissed: true), isFalse);
  });

  testWidgets('the Up next card names the sleep timer instead of counting', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        child: _app(
          UpNextCard(
            item: _item,
            remaining: null,
            stopping: true,
            onPlay: () {},
            onPlayItem: (_) {},
            onDismiss: () {},
            onDock: () {},
          ),
        ),
      ),
    );
    expect(find.textContaining('Sleep timer stops here'), findsOneWidget);
    expect(find.textContaining('Up next in'), findsNothing);
  });

  for (final small in [true, false]) {
    testWidgets('the next item can be cancelled, small=$small', (tester) async {
      var cancelled = 0;
      await tester.pumpWidget(
        _app(
          SizedBox(
            width: 152,
            child: Center(
              child: CancelNextButton(
                seconds: 9,
                small: small,
                onCancel: () => cancelled++,
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Cancel'));
      expect(cancelled, 1);
    });
  }

  testWidgets('Previous previews the restart it will do', (tester) async {
    await tester.pumpWidget(
      _app(
        QueueControl(
          item: _item,
          previous: true,
          restarts: true,
          onPressed: () {},
        ),
      ),
    );
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(find.byType(QueueControl)));
    await tester.pumpAndSettle();
    expect(find.textContaining('Restart'), findsOneWidget);
    await mouse.removePointer();
  });

  testWidgets('the end screen says when the next episode airs', (tester) async {
    await tester.pumpWidget(
      _app(
        EndScreen(
          next: null,
          upcoming: ImdbEpisode(
            title: ImdbTitle(id: 'tt2', title: 'Later'),
            seasonNumber: 2,
            episodeNumber: 5,
            releaseDate: const ImdbDate(year: 2999, month: 3, day: 4),
          ),
          onPlayNext: () {},
          onReplay: () {},
          onBack: () {},
        ),
      ),
    );
    expect(find.textContaining('airs'), findsOneWidget);
    expect(find.textContaining('4'), findsWidgets);
    expect(find.textContaining('2999'), findsOneWidget);
  });

  testWidgets('a compromise is explained, not called a failure', (
    tester,
  ) async {
    final candidate = _candidate(1);
    await tester.pumpWidget(
      _app(
        SwitchingPrompt(
          status: StreamStatus(
            stage: StreamStage.failed,
            problem: 'Only 720p was found.',
            torrent: candidate,
          ).switching(candidate, const Duration(seconds: 15)),
          onChoose: () {},
          onNow: () {},
        ),
      ),
    );
    expect(find.text('Only 720p was found.'), findsOneWidget);
    expect(find.textContaining('closest torrent in 15s'), findsOneWidget);
    expect(find.textContaining('couldn’t start'), findsNothing);
  });

  testWidgets('without a countdown the prompt only offers the torrent', (
    tester,
  ) async {
    final candidate = _candidate(1);
    var played = 0;
    await tester.pumpWidget(
      _app(
        SwitchingPrompt(
          status: StreamStatus(
            stage: StreamStage.failed,
            problem: 'Only 720p was found.',
            torrent: candidate,
          ).switching(candidate, null),
          onChoose: () {},
          onNow: () => played++,
        ),
      ),
    );
    expect(find.text('Closest torrent'), findsOneWidget);
    expect(find.textContaining(RegExp(r'in \d+s')), findsNothing);
    expect(find.byType(ProgressTrack), findsNothing);
    await tester.tap(find.text('Play now'));
    expect(played, 1);
  });

  testWidgets('the volume slider takes the clock\'s room on a full bar', (
    tester,
  ) async {
    final actions = _Actions();
    addTearDown(actions.ui.dispose);
    Future<void> show(double spare) => tester.pumpWidget(
      _app(
        Align(
          alignment: Alignment.centerLeft,
          child: VolumeControl(
            volume: 50,
            actions: actions,
            spare: spare,
            clockWidth: 120,
            clock: const SizedBox(width: 120, child: Text('clock')),
          ),
        ),
      ),
    );
    await show(0);
    final closed = tester.getSize(find.byType(VolumeControl)).width;
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(
      tester.getTopLeft(find.byType(VolumeControl)) + const Offset(10, 10),
    );
    await tester.pumpAndSettle();
    expect(find.text('clock'), findsNothing);
    expect(
      tester.getSize(find.byType(VolumeControl)).width,
      lessThanOrEqualTo(closed),
    );
    await show(300);
    await tester.pumpAndSettle();
    expect(find.text('clock'), findsOneWidget);
    await mouse.removePointer();
  });

  testWidgets('a failed torrent search keeps its query and can be retried', (
    tester,
  ) async {
    final titles = <String?>[];
    var fail = false;
    final found = TorrentResolution(
      query: TorrentQuery(title: 'Movie'),
      candidates: [_candidate(1), _candidate(2)],
      failures: [],
    );
    final status = ValueNotifier<StreamStatus?>(
      StreamStatus(stage: StreamStage.streaming, options: found),
    );
    addTearDown(status.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...libraryOverrides(),
          torrentSearchProvider.overrideWithValue((
            item, {
            title,
            cancel,
          }) async {
            titles.add(title);
            if (fail) throw StateError('offline');
            return found;
          }),
        ],
        child: _app(
          SizedBox(
            width: 560,
            height: 560,
            child: TorrentsPanel(
              item: _item,
              status: status,
              onSwitch: (_, _) {},
              onClose: () {},
            ),
          ),
        ),
      ),
    );
    fail = true;
    await tester.enterText(find.byType(EditableText), 'Other name');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(titles, ['Other name']);
    expect(find.text('Try again'), findsOneWidget);
    // The list it replaced, and the title, are still there.
    expect(find.text('Other name'), findsOneWidget);
    fail = false;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(titles, ['Other name', 'Other name']);
    expect(find.text('Try again'), findsNothing);
  });
}
