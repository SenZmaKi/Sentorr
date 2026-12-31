import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:sentorr/player/local_tracks.dart';
import 'package:sentorr/player/playback_tracks.dart';

import '../support/fake_playback.dart';

class _Player extends FakePlayback {
  void has(Tracks tracks) =>
      tracksController.add((state = state.copyWith(tracks: tracks)).tracks);

  /// What MediaKit says is chosen, whatever libmpv then selects.
  void request(Track track) =>
      trackController.add((state = state.copyWith(track: track)).track);
}

void main() {
  late _Player native;
  late String shown;

  Future<void> show(
    WidgetTester tester, {
    required Future<String?> Function() audio,
    required Future<String?> Function() subtitle,
    required String Function(PlaybackTracks) describe,
  }) => tester.pumpWidget(
    ValueListenableBuilder(
      valueListenable: LocalTracks(
        Player(platformPlayer: native),
        failed: ValueNotifier(null),
        readAudioId: audio,
        readSubtitleId: subtitle,
      ),
      builder: (context, tracks, _) {
        shown = describe(tracks);
        return const SizedBox();
      },
    ),
  );

  setUp(() => native = _Player());

  testWidgets('shows native audio despite requested state', (tester) async {
    native.has(
      const Tracks(
        audio: [
          AudioTrack('1', null, 'eng'),
          AudioTrack('2', 'Original', 'jpn'),
        ],
      ),
    );
    final pending = Completer<void>();
    var nativeId = '2';
    await show(
      tester,
      audio: () async {
        await pending.future;
        return nativeId;
      },
      subtitle: () async => 'no',
      describe: (t) => t.playing?.label ?? '${t.audio.length} available',
    );
    expect(shown, '2 available');
    pending.complete();
    await tester.pump();
    await tester.pump();
    expect(shown, 'Japanese · Original');
    native.request(const Track(audio: AudioTrack('1', null, null)));
    await tester.pump();
    await tester.pump();
    expect(shown, 'Japanese · Original');
    nativeId = '1';
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(shown, 'English');
    // Nothing keeps asking libmpv once the menu is gone.
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('native subtitle selection ignores requests and stale reads', (
    tester,
  ) async {
    const english = SubtitleTrack('3', null, 'eng');
    const russian = SubtitleTrack('1', null, 'rus');
    native.has(const Tracks(subtitle: [english, russian]));
    native.request(const Track(subtitle: english));
    var pending = Completer<String?>();
    var fail = false;
    await show(
      tester,
      audio: () async => 'no',
      subtitle: () async {
        if (fail) throw StateError('unavailable');
        return pending.future;
      },
      describe: (t) => t.captions?.label ?? 'none',
    );
    final stale = pending;
    pending = Completer<String?>();
    native.request(const Track(subtitle: russian));
    await tester.pump();
    pending.complete('1');
    await tester.pump();
    await tester.pump();
    expect(shown, 'Russian');
    stale.complete('3');
    await tester.pump();
    await tester.pump();
    expect(shown, 'Russian');
    pending = Completer<String?>()..complete('3');
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(shown, 'English');
    fail = true;
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(shown, 'none');
    await tester.pumpWidget(const SizedBox());
  });
}
