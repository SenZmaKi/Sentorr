import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/imdb/models.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/player/queue_builder.dart';
import 'package:sentorr/player/session.dart';
import 'package:sentorr/player/stream/torrent_playback.dart';
import 'package:sentorr/sync/elsewhere.dart';
import 'package:sentorr/sync/payload.dart';
import 'package:sentorr/torrents/models.dart';
import 'package:sentorr/torrents/resolution_models.dart';
import 'package:sentorr/ui/pages/player/player_ui.dart';
import 'package:sentorr/ui/pages/player/queue_list.dart';
import 'package:sentorr/ui/pages/torrent_picker/torrent_option.dart';
import 'package:sentorr/ui/shared/layout/adaptive.dart';
import 'package:sentorr/ui/shared/player_view.dart';

import '../support/resolver_release.dart';
import '../support/tv.dart';
import 'player_tv_support.dart';

const _upright = Size(390, 844), _sideways = Size(740, 360);

/// A phone in hand: what the picture itself and the deck answer to.
void main() {
  // Widths matter at large text, and the test font's are far off.
  setUpAll(loadTvFonts);

  Future<void> open(TvPlayer player, Size size, {int index = 0}) =>
      player.open(index: index, size: size, input: InputMode.touch);

  for (final (size, text) in [
    (_upright, 1.0),
    (_sideways, 1.0),
    (_upright, 2.0),
    // Fractional text once overflowed by a rounding error.
    (const Size(361, 794), 0.9),
    (const Size(794, 361), 0.9),
  ]) {
    playerTest('everything is in reach at $size, text at $text', (
      tester,
      player,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = text;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await open(player, size);
      player.ui.wake();
      await settleTv(tester);
      for (final name in ['Pause', 'Settings', 'Captions', 'Full screen']) {
        expect(find.byTooltip(name).hitTestable(), findsOneWidget);
      }
      await tester.tap(
        find.text('Episodes').evaluate().isEmpty
            ? find.byTooltip('Episodes')
            : find.text('Episodes'),
      );
      await settleTv(tester);
      expect(player.ui.panel, PlayerPanel.queue);
      player.ui.closePanel();
      await settleTv(tester);
      await tester.tap(find.byTooltip('More'));
      await settleTv(tester);
      expect(find.text('Download'), findsOneWidget);
      expect(find.text('Reviews'), findsOneWidget);
      expect(find.text('Stop and close'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  for (final size in [_upright, const Size(1180, 820)]) {
    playerTest('a download under way is managed from More at $size', (
      tester,
      player,
    ) async {
      await player.open(
        size: size,
        input: InputMode.touch,
        overrides: [
          elsewhereOfProvider.overrideWith(
            (ref, id) => Elsewhere.coming(
              'laptop',
              'Laptop',
              PeerDownload(
                item: PlaybackItem(
                  title: ImdbTitle(id: id, title: 'Episode'),
                ),
                transfer: PeerTransfer.downloading,
                progress: .42,
              ),
            ),
          ),
        ],
      );
      player.ui.wake();
      await settleTv(tester);
      await tester.tap(find.byTooltip('More'));
      await settleTv(tester);
      await tester.tap(find.text('On Laptop 42%'));
      await settleTv(tester);
      expect(find.text('Download here too').hitTestable(), findsOneWidget);
    });
  }

  for (final (size, input) in [
    (const Size(794, 361), InputMode.touch),
    (_upright, InputMode.touch),
    (const Size(900, 600), InputMode.pointer),
    (const Size(1280, 800), InputMode.pointer),
  ]) {
    playerTest('the deck fits at every width out of the corner to $size', (
      tester,
      player,
    ) async {
      await player.open(size: size, input: input);
      final view = player.container.read(playerViewProvider.notifier);
      view.minimize();
      await settleTv(tester);
      view.expand();
      player.ui.wake();
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 10));
        expect(tester.takeException(), isNull);
      }
    });
  }

  for (final input in [InputMode.touch, InputMode.pointer]) {
    playerTest('the deck fits the narrowest it is drawn with ${input.name}', (
      tester,
      player,
    ) async {
      await player.open(size: const Size(360, 600), input: input);
      // The widths it passes through growing out of the corner.
      final problems = <double, Object?>{};
      for (var width = 290.0; width <= 360; width += 5) {
        tester.view.physicalSize = Size(width, 600);
        player.ui.wake();
        // The player takes a moment to follow the window.
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        problems[width] = tester.takeException();
      }
      problems.removeWhere((_, problem) => problem == null);
      expect(problems, isEmpty);
    });
  }

  playerTest('a tap on the picture shows the controls, the next pauses', (
    tester,
    player,
  ) async {
    await open(player, _sideways);
    await player.playback.play();
    await tester.pump();
    player.ui.putAway();
    await settleTv(tester);
    Future<void> tap() async {
      await tester.tapAt(const Offset(370, 120));
      // Taps are told apart by the clock on the wall.
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 320)),
      );
      await tester.pump(const Duration(milliseconds: 320));
      await tester.pump();
    }

    await tap();
    expect(player.ui.controlsVisible, isTrue);
    expect(player.playback.state.playing, isTrue);
    await tap();
    expect(player.playback.state.playing, isFalse);
    await tap();
    expect(player.playback.state.playing, isTrue);
  });

  test('the queue is named for what it holds, also before it is there', () {
    String named(ImdbTitle title) =>
        sessionQueueLabel(PlayerSession(request: PlayTitle(title)));
    expect(
      named(ImdbTitle(id: 'tt1', title: 'Show', canHaveEpisodes: true)),
      'Episodes',
    );
    expect(named(ImdbTitle(id: 'tt2', title: 'Movie')), 'Up next');
  });

  playerTest('a phone on its side lists torrents and streams the one picked', (
    tester,
    player,
  ) async {
    await player.open(size: const Size(792, 360), input: InputMode.touch);
    final found = [
      for (var i = 1; i <= 8; i++)
        TorrentCandidate(
          release: release(i),
          score: 1,
          qualityScore: 1,
          availabilityScore: 1,
          sizeScore: 1,
          requiresFileSelection: false,
        ),
    ];
    player.engine.streaming.status.value = StreamStatus(
      stage: StreamStage.streaming,
      torrent: found.first,
      options: TorrentResolution(
        query: TorrentQuery(title: 'Show'),
        candidates: found,
        failures: const [],
      ),
    );
    player.ui.toggle(PlayerPanel.torrents);
    await settleTv(tester);
    final rows = find.byType(TorrentOption).hitTestable();
    expect(rows.evaluate().length, greaterThan(1));
    expect(find.text('Stream this torrent'), findsNothing);
    final last = tester.widget<TorrentOption>(rows.last).candidate;
    await tester.tap(rows.last);
    await settleTv(tester);
    // Not left under the button it brought up.
    final picked = find.byWidgetPredicate(
      (w) => w is TorrentOption && identical(w.candidate, last),
    );
    final button = find.text('Stream this torrent').hitTestable();
    expect(button, findsOneWidget);
    expect(
      tester.getBottomLeft(picked).dy,
      lessThanOrEqualTo(tester.getTopLeft(button).dy),
    );
    await tester.tap(find.byTooltip('Close'));
    await settleTv(tester);
    expect(player.ui.panel, PlayerPanel.none);
  });

  playerTest('pulling up opens the episodes', (tester, player) async {
    await open(player, _sideways);
    await tester.dragFrom(const Offset(370, 120), const Offset(0, -100));
    await settleTv(tester);
    expect(player.ui.panel, PlayerPanel.queue);
  });

  playerTest('holding hurries, and letting go restores the speed', (
    tester,
    player,
  ) async {
    await open(player, _sideways);
    await player.playback.play();
    await tester.pump();
    final hold = await tester.startGesture(const Offset(500, 120));
    await tester.pump(const Duration(seconds: 1));
    expect(player.playback.state.rate, 2);
    await hold.up();
    await tester.pump();
    expect(player.playback.state.rate, 1);
  });
}
