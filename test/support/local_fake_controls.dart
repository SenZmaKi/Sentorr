import 'package:sentorr/player/engine.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/player/playback_controls.dart';
import 'package:sentorr/player/playback_intent.dart';
import 'package:sentorr/player/session.dart';
import 'package:sentorr/player/stream/torrent_playback.dart';

import 'fake_controls.dart';

/// [FakeControls] over an engine in this app, which opens an item only some
/// time after the queue moves to it.
class LocalFakeControls extends FakeControls {
  LocalFakeControls(super.session) {
    engine.streaming.item = session.value?.current;
  }

  final engine = FakeEngine();

  @override
  late final local = LocalPlayback(engine, PlayerSessionNotifier());
}

class FakeEngine implements PlaybackEngine {
  @override
  final FakeStreaming streaming = FakeStreaming();
  @override
  final FakeIntent intent = FakeIntent();
  bool silenced = false;

  @override
  Future<void> silence() async => silenced = true;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeIntent implements PlaybackIntent {
  @override
  bool wanted = true;
  @override
  bool Function() allowed = () => true;
  @override
  bool outside = false;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeStreaming implements TorrentPlayback {
  @override
  PlaybackItem? item;
  @override
  Duration resumePosition = Duration.zero;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
