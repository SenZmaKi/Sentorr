import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sentorr/player/engine.dart';
import 'package:sentorr/player/linked/linked_player.dart';
import 'package:sentorr/player/session.dart';
import 'package:sentorr/player/stream/parked_stream.dart';
import 'package:sentorr/sync/move/notifier.dart';
import 'package:sentorr/sync/places.dart';
import 'package:sentorr/sync/session/shared_session.dart';
import 'package:sentorr/torrents/engine.dart';

import 'options.dart';

/// Taps the TV and then this device, as the player's picker does, letting
/// each play for a while. Ends on the TV. Returns when each tap was.
Future<List<Map<String, Object?>>> moveBackAndForth(
  ProviderContainer container,
  LabOptions options,
  String tv,
) async {
  final move = container.read(moveProvider.notifier);
  // As its button on the page would.
  container.listen(moveProvider, (_, _) {});
  final taps = <Map<String, Object?>>[];

  Future<void> to(String name, bool Function(PlaybackPlace) which) async {
    if (options.late && name == 'Phone') {
      // As it does five minutes after its player closed.
      container.read(parkedStreamsProvider).take('');
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
    final place = container.read(playbackPlacesProvider).firstWhere(which);
    if (!options.cold) {
      move.opened();
      // About as long as reading the list and choosing takes.
      await Future<void>.delayed(const Duration(milliseconds: 1500));
    }
    taps.add({'to': name, 'at': DateTime.now().microsecondsSinceEpoch});
    await move.choose(place);
    move.closed(place);
    final problem = container.read(moveProvider).failure;
    if (problem != null) {
      throw StateError('Did not move to $name: ${problem.reason}');
    }
    await waitFor('playback on $name', () {
      final here = container.read(playerSessionProvider) != null;
      final there = container.read(linkedPlaybackProvider);
      return place.isHere
          ? here && there == null
          : !here && there?.session.status == SessionStatus.playing;
    }, limit: const Duration(seconds: 15));
    await Future<void>.delayed(const Duration(seconds: 3));
    if (place.isHere && options.partial) {
      final torrents = container.read(torrentEngineProvider).torrents.length;
      final streaming = container.read(playbackEngineProvider).streaming;
      if (torrents != 1 || streaming.peerFile != null) {
        throw StateError('Not its own torrent: $torrents open');
      }
    }
  }

  for (var i = 0; i < options.rounds; i++) {
    if (i > 0) await to('Phone', (p) => p.isHere);
    await to('TV', (p) => p.id == tv);
  }
  return taps;
}
