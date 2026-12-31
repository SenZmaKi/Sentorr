import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/imdb/models.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/player/playback_tracks.dart';
import 'package:sentorr/sync/session/session_topic.dart';
import 'package:sentorr/sync/session/shared_session.dart';

void main() {
  final session = SharedSession(
    id: 's1',
    epoch: 4,
    items: [
      PlaybackItem(
        title: ImdbTitle(id: 'tt1', title: 'One'),
      ),
      PlaybackItem(
        title: ImdbTitle(id: 'tt2', title: 'Two'),
      ),
    ],
    index: 1,
    status: SessionStatus.playing,
    wanted: true,
    anchor: const PositionAnchor(
      position: Duration(minutes: 12),
      rate: 1.5,
      at: Duration(hours: 1),
    ),
    duration: const Duration(minutes: 40),
    buffered: const [(start: 0, end: 0.5)],
    volume: 130,
    tracks: const PlaybackTracks(
      audio: [MediaTrack('1', 'English')],
      playing: MediaTrack('1', 'English'),
    ),
    captions: const PlaybackCaptions(
      enabled: true,
      fileId: 'file 2',
      tracks: [CaptionTrack('file 2', 'French', file: true, progress: 0.4)],
    ),
  );
  Map<String, dynamic> wire() =>
      jsonDecode(jsonEncode(sessionTopic.encode(session)))
          as Map<String, dynamic>;

  test('a session arrives as it was sent', () {
    final read = sessionTopic.decode(wire())!;
    expect(sessionTopic.encode(read), sessionTopic.encode(session));
    expect(read.item.id, 'tt2');
  });

  test('a session that would control the wrong thing is refused', () {
    for (final broken in <Map<String, dynamic>>[
      {'index': 2},
      {
        'items': [...wire()['items'] as List, 'junk'],
      },
      {'status': 'later'},
      {'anchor': null},
    ]) {
      expect(sessionTopic.decode({...wire(), ...broken}), isNull);
    }
  });

  test('position moves with the clock, and never before its anchor', () {
    Duration at(Duration now) => session.anchor.positionAt(now);
    expect(
      at(const Duration(hours: 1, seconds: 10)),
      const Duration(minutes: 12, seconds: 15),
    );
    expect(at(const Duration(minutes: 59)), const Duration(minutes: 12));
  });
}
