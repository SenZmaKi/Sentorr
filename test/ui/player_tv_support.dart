import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:sentorr/imdb/models.dart';
import 'package:sentorr/player/buffering.dart';
import 'package:sentorr/player/cache_ranges.dart';
import 'package:sentorr/player/engine.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/player/picture.dart';
import 'package:sentorr/player/playback_events.dart';
import 'package:sentorr/player/playback_intent.dart';
import 'package:sentorr/player/preview/controller.dart';
import 'package:sentorr/player/queue_builder.dart';
import 'package:sentorr/player/session.dart';
import 'package:sentorr/player/stream/torrent_playback.dart';
import 'package:sentorr/player/sound.dart';
import 'package:sentorr/player/track_delay.dart';
import 'package:sentorr/player/volume.dart';
import 'package:sentorr/settings/file_delays.dart';
import 'package:sentorr/settings/models.dart';
import 'package:sentorr/app/services.dart';
import 'package:sentorr/settings/playback_preferences.dart';
import 'package:sentorr/settings/sound_settings.dart';
import 'package:sentorr/settings/repository.dart';
import 'package:sentorr/shared/net/net.dart';
import 'package:sentorr/skip/detection.dart';
import 'package:sentorr/skip/models.dart';
import 'package:sentorr/skip/provider.dart';
import 'package:sentorr/ui/pages/player/player_host.dart';
import 'package:sentorr/ui/pages/player/player_ui.dart';
import 'package:sentorr/ui/components/buttons.dart';
import 'package:sentorr/ui/components/remote/remote.dart';
import 'package:sentorr/ui/shared/player_view.dart';
import 'package:sentorr/torrents/resolution_models.dart';
import 'package:torrent_stream/torrent_stream.dart';

import '../support/fake_following.dart';
import '../support/fake_history.dart';
import '../support/fake_imdb.dart';
import '../support/fake_library.dart';
import '../support/fake_lists.dart';
import '../support/fake_playback.dart';
import '../support/fake_sync.dart';
import '../support/resolver_release.dart';
import '../support/tv.dart';

/// Playback that answers play and pause as a real player would.
class TvPlayback extends FakePlayback {
  @override
  Future<void> play() async => _set(true);
  @override
  Future<void> pause() async => _set(false);
  @override
  Future<void> setVolume(double volume) async =>
      state = state.copyWith(volume: volume);
  @override
  Future<void> setRate(double rate) async {
    state = state.copyWith(rate: rate);
    rateController.add(rate);
  }

  void _set(bool playing) {
    state = state.copyWith(playing: playing);
    emitPlaying(playing);
  }

  void moveTo(Duration position) {
    state = state.copyWith(position: position);
    emitPosition(position);
  }

  void complete() {
    state = state.copyWith(completed: true, playing: false);
    completedController.add(true);
    emitPlaying(false);
  }

  void lasts(Duration duration) {
    state = state.copyWith(duration: duration, width: 1920, height: 1080);
    durationController.add(duration);
    widthController.add(1920);
  }
}

class _Video implements VideoController {
  _Video(this.player);
  @override
  final Player player;
  @override
  final notifier = ValueNotifier(null);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class TvEngine implements PlaybackEngine {
  final playback = TvPlayback();

  /// The delays kept for each file.
  var delays = <String, FileDelays>{};

  /// Every seek asked of the engine.
  final seeks = <Duration>[];

  @override
  late final player = Player(platformPlayer: playback);
  @override
  late final video = _Video(player);
  @override
  late final TorrentPlayback streaming = _Streaming(player);
  @override
  late final intent = PlaybackIntent(player, streaming);
  @override
  late final cacheRanges = PlaybackCacheRanges.forPlayer(
    player,
    streaming.status,
  );
  @override
  late final previews = PreviewController(
    source: () => null,
    allowed: () => false,
  );
  @override
  late final volume = PlaybackVolume(player, const PlaybackPreferences(), null);
  @override
  late final delay = TrackDelay(
    player,
    streaming.status,
    saved: (file) => delays[file],
    remember: (file, value) => delays = value.rememberIn(delays, file),
  );
  @override
  late final picture = PlaybackPicture(
    streaming.status,
    titleId: () => streaming.item?.titleId,
  );
  @override
  late final sound = PlaybackSound(player, const SoundSettings(), null);
  @override
  final buffering = PlaybackBuffering();
  @override
  final events = PlaybackEvents();
  @override
  PlayerState get state => player.state;
  @override
  PlayerStream get stream => player.stream;
  @override
  VideoCompatibility currentVideoCompatibility = const VideoCompatibility()
      .normalized();
  @override
  VideoCompatibility preferredVideoCompatibility(VideoFormat? format) =>
      const VideoCompatibility().normalized();
  @override
  VideoFormat? get videoFormat => null;
  @override
  Future<VideoDecoderMode?> activeVideoDecoder() async => null;
  @override
  bool get usingVideoFallback => false;
  @override
  bool get supportsFrameCapture => true;
  @override
  int get seekGeneration => seeks.length;
  @override
  bool get pastStart => state.position > const Duration(seconds: 3);
  @override
  Future<void> silence() async {}
  @override
  Future<void> setVolume(double level) => player.setVolume(level);
  @override
  Future<void> setRate(double speed) => player.setRate(speed);
  @override
  Future<void> seek(Duration position) async {
    seeks.add(position);
    playback.moveTo(position);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Streaming extends TorrentPlayback {
  _Streaming(Player player)
    : super(
        player: player,
        engine: FakeStreamingEngine(),
        configFor: (_) async =>
            TorrentStreamConfig(cacheDirectory: Directory.systemTemp.path),
        fetchMetadata: (_, _) async => Uint8List(0),
        find: (_, _) async => throw StateError('unused'),
        outputReady: () async {},
      );

  @override
  PlaybackItem? item;
}

/// Keeps changed settings in the provider alone.
class _MemorySettings implements SettingsRepository {
  @override
  Future<void> save(AppSettings settings) async {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Detection implements SkipDetection {
  @override
  final segments = ValueNotifier(const EpisodeSegments());
  @override
  bool get ready => true;
  @override
  Map<String, String> get status => {};
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _Session extends PlayerSessionNotifier {
  @override
  void close() => state = null;

  /// The queue could not be built, with nothing to play yet.
  void fail() => state = PlayerSession(
    request: state!.request,
    error: StateError('offline'),
  );
}

/// A test of [TvPlayer], closed before its timers are checked for.
void playerTest(
  String name,
  Future<void> Function(WidgetTester tester, TvPlayer player) body,
) => testWidgets(name, (tester) async {
  final player = TvPlayer(tester);
  await body(tester, player);
  await player._dispose();
});

/// The app with a player over it, on a television.
class TvPlayer {
  TvPlayer(this.tester);

  final WidgetTester tester;
  final engine = TvEngine();
  final _detection = _Detection();
  final _network = NetworkClient(http2: false, logging: false);
  late final ProviderContainer container;

  TvPlayback get playback => engine.playback;
  PlayerUi get ui =>
      tester.widget<PlayerUiScope>(find.byType(PlayerUiScope)).notifier!;
  PlayerView get view => container.read(playerViewProvider);
  PlayerSession? get session => container.read(playerSessionProvider);

  /// The picture itself has focus, rather than a control.
  bool get onPicture =>
      FocusManager.instance.primaryFocus?.debugLabel == 'Player';
  bool get onSeekBar =>
      FocusManager.instance.primaryFocus?.debugLabel == 'Seek bar';

  void stage(StreamStage stage) => engine.streaming.status.value = StreamStatus(
    stage: stage,
    next: stage == StreamStage.switching ? _candidate : null,
    problem: 'No one is sharing it.',
  );

  static final _candidate = TorrentCandidate(
    release: release(1),
    score: 1,
    qualityScore: 1,
    availabilityScore: 1,
    sizeScore: 1,
    requiresFileSelection: false,
  );

  Future<void> failQueue() async {
    (container.read(playerSessionProvider.notifier) as _Session).fail();
    await settleTv(tester);
  }

  /// Offers to skip an intro from [start] to [end].
  Future<void> intro(int start, int end) async {
    _detection.segments.value = EpisodeSegments({
      SegmentKind.intro: Segment(
        SegmentKind.intro,
        Duration(seconds: start),
        Duration(seconds: end),
        SkipSource.chapters,
      ),
    });
    await tester.pump();
    await tester.pump();
  }

  /// Passes time without the many frames [settleTv] would take.
  Future<void> wait(Duration duration) async {
    await tester.pump(duration);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
  }

  /// Android's Back: a key, then a pop when nothing took the key.
  Future<void> back() async {
    await tester.binding.handlePopRoute();
    await settleTv(tester);
  }

  static List<PlaybackItem> episodes(int count) => [
    for (var i = 1; i <= count; i++)
      PlaybackItem(
        title: ImdbTitle(id: 'tt10$i', title: 'Episode $i'),
        series: ImdbTitle(id: 'tt1', title: 'Show', typeId: 'tvSeries'),
        season: 1,
        episode: i,
      ),
  ];

  Future<void> open({
    int items = 3,
    int index = 0,
    StreamStage stage = StreamStage.streaming,
    Duration duration = const Duration(hours: 1),
    Duration position = const Duration(minutes: 10),
    AppSettings settings = const AppSettings(),
    Widget app = const _App(),
    Brightness brightness = Brightness.dark,
  }) async {
    container = ProviderContainer(
      overrides: [
        ...watchListsOverrides(),
        ...followedSeriesOverrides(),
        ...syncOverrides(),
        ...libraryOverrides(),
        ...watchHistoryOverrides(),
        imdbRepositoryProvider.overrideWithValue(
          FakeImdbRepository(
            trending: [ImdbTitle(id: 'tt1', title: 'Show', typeId: 'tvSeries')],
            seasons: {
              'tt1': [1, 2],
            },
            episodes: {
              for (final season in [1, 2])
                'tt1/$season': [
                  for (var i = 1; i <= 3; i++)
                    ImdbEpisode(
                      title: ImdbTitle(
                        id: 'tt${season}0$i',
                        title: 'Episode ${season == 1 ? '' : '$season.'}$i',
                      ),
                      seasonNumber: season,
                      episodeNumber: i,
                    ),
                ],
            },
          ),
        ),
        initialSettingsProvider.overrideWithValue(settings),
        settingsRepositoryProvider.overrideWithValue(_MemorySettings()),
        networkClientProvider.overrideWithValue(_network),
        playbackEngineProvider.overrideWithValue(engine),
        skipDetectionProvider.overrideWithValue(_detection),
        playerSessionProvider.overrideWith(_Session.new),
      ],
    );
    if (duration > Duration.zero) playback.lasts(duration);
    playback.state = playback.state.copyWith(position: position, playing: true);
    this.stage(stage);
    await pumpTv(
      tester,
      Scaffold(
        body: PlayerHost(child: PageFocus(child: app)),
      ),
      container: container,
      brightness: brightness,
      page: false,
    );
    final all = episodes(items);
    (engine.streaming as _Streaming).item = all[index];
    container
        .read(playerSessionProvider.notifier)
        .play(
          PlayTitle(all.first.series!),
          queue: PlayQueue(items: all, index: index, kind: QueueKind.episodes),
        );
    await settleTv(tester);
    playback.emitPlaying(true);
    await settleTv(tester);
  }

  Future<void> openAndWatch() async {
    await open();
    await watch();
  }

  /// Lets the controls that show on opening go.
  Future<void> watch() async {
    await wait(const Duration(seconds: 7));
    expect(ui.controlsVisible, isFalse);
    expect(onPicture, isTrue);
  }

  Future<void> _dispose() async {
    await tester.pumpWidget(const SizedBox());
    container.dispose();
    _network.close();
    engine.cacheRanges.dispose();
    engine.intent.dispose();
    engine.delay.dispose();
    engine.picture.dispose();
    engine.sound.dispose();
    engine.streaming.dispose();
    engine.previews.dispose();
    await tester.pump(const Duration(minutes: 1));
  }
}

class _App extends StatelessWidget {
  const _App();

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topLeft,
    child: Padding(
      padding: const EdgeInsets.all(48),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final label in ['One', 'Two', 'Three'])
            InitialFocus(
              enabled: label == 'One',
              child: SButton(label: label, onPressed: () {}),
            ),
        ],
      ),
    ),
  );
}
