import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:sentorr/ui/pages/player/track_selection.dart';
import 'package:sentorr/ui/pages/player/menu_rows.dart';
import 'package:sentorr/ui/components/scrolling_text.dart';
import 'package:sentorr/ui/shared/theme/theme.dart';
import 'package:sentorr/player/track_labels.dart';

import '../support/fake_playback.dart';

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('shows native audio despite requested state in $brightness', (
      tester,
    ) async {
      final player = Player(platformPlayer: FakePlayback());
      addTearDown(player.dispose);
      const japanese = AudioTrack(
        '2',
        'Original theatrical surround soundtrack',
        'jpn',
      );
      const tracks = Tracks(audio: [AudioTrack('1', null, 'eng'), japanese]);
      final pending = Completer<String?>();
      var nativeId = '2';
      Future<void> show(Track track) => tester.pumpWidget(
        MaterialApp(
          theme: buildSentorrTheme(brightness),
          home: Scaffold(
            body: SizedBox(
              width: 300,
              child: PlayerTrackSelection(
                player: player,
                tracks: tracks,
                track: track,
                readAudioId: () async {
                  await pending.future;
                  return nativeId;
                },
                builder: (selection) => PlayerMenuRow(
                  label: 'Audio',
                  value: selection.audio.id == 'auto'
                      ? '2 available'
                      : audioLabel(selection.audio),
                  scrollValue: selection.audio.id != 'auto',
                  selected: selection.audio.id == japanese.id,
                  onTap: () {},
                ),
              ),
            ),
          ),
        ),
      );
      await show(const Track());
      expect(find.text('2 available'), findsOneWidget);
      pending.complete('2');
      await tester.pump();
      final row = tester.widget<PlayerMenuRow>(find.byType(PlayerMenuRow));
      expect(row.value, audioLabel(japanese));
      expect(row.scrollValue, isTrue);
      expect(row.selected, isTrue);
      expect(find.byType(ScrollingText), findsOneWidget);
      await show(const Track(audio: AudioTrack('1', null, null)));
      await tester.pump();
      expect(
        tester.widget<PlayerMenuRow>(find.byType(PlayerMenuRow)).value,
        audioLabel(japanese),
      );
      nativeId = '1';
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(
        tester.widget<PlayerMenuRow>(find.byType(PlayerMenuRow)).value,
        'English',
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
    testWidgets(
      'native subtitle selection ignores requests and stale reads in $brightness',
      (tester) async {
        final player = Player(platformPlayer: FakePlayback());
        addTearDown(player.dispose);
        const english = SubtitleTrack('3', null, 'eng');
        const russian = SubtitleTrack('1', null, 'rus');
        const tracks = Tracks(subtitle: [english, russian]);
        var pending = Completer<String?>();
        var fail = false;
        Future<void> show(SubtitleTrack requested) => tester.pumpWidget(
          MaterialApp(
            theme: buildSentorrTheme(brightness),
            home: PlayerTrackSelection(
              player: player,
              tracks: tracks,
              track: Track(subtitle: requested),
              readAudioId: () async => 'no',
              readSubtitleId: () async {
                if (fail) throw StateError('unavailable');
                return pending.future;
              },
              builder: (selection) => Text(selection.subtitle.id),
            ),
          ),
        );
        await show(english);
        final stale = pending;
        pending = Completer<String?>();
        await show(russian);
        pending.complete('1');
        await tester.pump();
        expect(find.text('1'), findsOneWidget);
        stale.complete('3');
        await tester.pump();
        expect(find.text('1'), findsOneWidget);
        pending = Completer<String?>()..complete('3');
        await tester.pump(const Duration(seconds: 1));
        await tester.pump();
        expect(find.text('3'), findsOneWidget);
        fail = true;
        await tester.pump(const Duration(seconds: 1));
        await tester.pump();
        expect(find.text('auto'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
}
