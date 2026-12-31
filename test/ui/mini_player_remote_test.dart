import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:sentorr/imdb/models.dart';
import 'package:sentorr/player/cache_ranges.dart';
import 'package:sentorr/player/engine.dart';
import 'package:sentorr/player/local_controls.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/player/playback_intent.dart';
import 'package:sentorr/player/session.dart';
import 'package:sentorr/player/stream/torrent_playback.dart';
import 'package:sentorr/ui/pages/player/mini_chrome.dart';
import 'package:sentorr/ui/pages/player/player_actions.dart';
import 'package:sentorr/ui/pages/player/player_input.dart';
import 'package:sentorr/ui/pages/player/player_ui.dart';
import 'package:sentorr/ui/shared/layout/adaptive.dart';
import 'package:sentorr/ui/shared/theme/theme.dart';
import 'package:torrent_stream/torrent_stream.dart';

import '../support/fake_playback.dart';

class _Engine implements PlaybackEngine {
  @override
  final player = Player(platformPlayer: FakePlayback());
  @override
  late final streaming = TorrentPlayback(
    player: player,
    engine: FakeStreamingEngine(),
    configFor: (_) async =>
        TorrentStreamConfig(cacheDirectory: Directory.systemTemp.path),
    fetchMetadata: (_, _) async => Uint8List(0),
    find: (_, _) async => throw StateError('unused'),
    outputReady: () async {},
  );
  @override
  late final intent = PlaybackIntent(player, streaming);
  @override
  late final cacheRanges = PlaybackCacheRanges.forPlayer(
    player,
    streaming.status,
  );
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _Actions implements PlayerActions {
  final engine = _Engine();
  @override
  late final controls = LocalPlaybackControls(engine, PlayerSessionNotifier());
  @override
  final ui = PlayerUi();
  int expanded = 0, closed = 0;
  @override
  void expand() => expanded++;
  @override
  Future<void> close() async => closed++;
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  testWidgets('a remote reaches the docked player from the app beneath it', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final actions = _Actions();
    final player = FocusNode(), app = FocusNode();
    addTearDown(player.dispose);
    addTearDown(app.dispose);
    await tester.pumpWidget(
      AdaptiveScope(
        input: InputMode.remote,
        child: MaterialApp(
          theme: buildSentorrTheme(Brightness.dark),
          home: Scaffold(
            body: Stack(
              children: [
                Align(
                  alignment: Alignment.topRight,
                  child: TextButton(
                    focusNode: app,
                    autofocus: true,
                    onPressed: () {},
                    child: const Text('Title'),
                  ),
                ),
                Positioned(
                  right: 24,
                  bottom: 24,
                  width: 356,
                  height: 200,
                  child: PlayerShortcuts(
                    enabled: false,
                    actions: actions,
                    focusNode: player,
                    child: MiniChrome(
                      actions: actions,
                      item: PlaybackItem(
                        title: ImdbTitle(id: 'tt1', title: 'Movie'),
                      ),
                      hasNext: false,
                      poppedOut: false,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(app.hasFocus, isTrue);
    double veil() => tester
        .widget<AnimatedOpacity>(
          find
              .descendant(
                of: find.byType(MiniChrome),
                matching: find.byType(AnimatedOpacity),
              )
              .first,
        )
        .opacity;
    expect(veil(), 0);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(player.hasFocus, isTrue);
    expect(player.hasPrimaryFocus, isFalse);
    expect(veil(), 1);
    // Close is nearest beneath; expand is across from it.
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    expect(actions.closed, 1);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.select);
    expect(actions.expanded, 1);

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.pumpAndSettle();
    expect(app.hasFocus, isTrue, reason: 'the app stays reachable');
    expect(veil(), 0);
    await tester.pumpWidget(const SizedBox());
    actions.engine.intent.dispose();
    actions.engine.streaming.dispose();
    actions.ui.dispose();
    actions.engine.cacheRanges.dispose();
  });
}
