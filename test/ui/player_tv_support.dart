import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/imdb/models.dart';
import 'package:sentorr/player/engine.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/player/queue_builder.dart';
import 'package:sentorr/player/session.dart';
import 'package:sentorr/player/stream/torrent_playback.dart';
import 'package:sentorr/settings/models.dart';
import 'package:sentorr/app/services.dart';
import 'package:sentorr/settings/repository.dart';
import 'package:sentorr/shared/net/net.dart';
import 'package:sentorr/skip/detection.dart';
import 'package:sentorr/skip/models.dart';
import 'package:sentorr/skip/provider.dart';
import 'package:sentorr/ui/pages/player/player_host.dart';
import 'package:sentorr/ui/pages/player/player_ui.dart';
import 'package:sentorr/ui/components/buttons.dart';
import 'package:sentorr/ui/components/remote/remote.dart';
import 'package:sentorr/ui/shared/layout/adaptive.dart';
import 'package:sentorr/ui/shared/player_view.dart';
import 'package:sentorr/torrents/resolution_models.dart';

import '../support/fake_following.dart';
import '../support/fake_history.dart';
import '../support/fake_imdb.dart';
import '../support/fake_library.dart';
import '../support/fake_lists.dart';
import '../support/fake_sync.dart';
import '../support/resolver_release.dart';
import '../support/tv.dart';
import '../support/tv_engine.dart';

export '../support/tv_engine.dart';

/// Keeps changed settings in the provider alone.
class _MemorySettings implements SettingsRepository {
  @override
  Future<void> save(AppSettings settings) async {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class TvDetection implements SkipDetection {
  @override
  final segments = ValueNotifier(const EpisodeSegments());
  @override
  bool get ready => true;
  @override
  Map<String, String> get status => {};
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class TvSession extends PlayerSessionNotifier {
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
  final _detection = TvDetection();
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
    (container.read(playerSessionProvider.notifier) as TvSession).fail();
    await settleTv(tester);
  }

  /// Offers to skip an intro from [start] to [end].
  Future<void> intro(int start, int end) =>
      segment(SegmentKind.intro, start, end);

  /// Offers to skip a [kind] from [start] to [end].
  Future<void> segment(SegmentKind kind, int start, int end) async {
    _detection.segments.value = EpisodeSegments({
      kind: Segment(
        kind,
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
    QueueKind kind = QueueKind.episodes,
    StreamStage stage = StreamStage.streaming,
    Duration duration = const Duration(hours: 1),
    Duration position = const Duration(minutes: 10),
    AppSettings settings = const AppSettings(),
    Widget app = const _App(),
    Brightness brightness = Brightness.dark,
    Size size = tvSize,
    InputMode input = InputMode.remote,
    List<PlaybackItem>? queue,
    FakeImdbRepository? imdb,
    List<Override> overrides = const [],
  }) async {
    container = ProviderContainer(
      overrides: [
        ...overrides,
        ...watchListsOverrides(),
        ...followedSeriesOverrides(),
        ...syncOverrides(),
        ...libraryOverrides(),
        ...watchHistoryOverrides(),
        imdbRepositoryProvider.overrideWithValue(
          imdb ??
              FakeImdbRepository(
                trending: [
                  ImdbTitle(id: 'tt1', title: 'Show', typeId: 'tvSeries'),
                ],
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
        playerSessionProvider.overrideWith(TvSession.new),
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
      size: size,
      input: input,
    );
    final all = queue ?? episodes(items);
    (engine.streaming as TvStreaming).item = all[index];
    container
        .read(playerSessionProvider.notifier)
        .play(
          PlayTitle(all.first.series ?? all.first.title),
          queue: PlayQueue(items: all, index: index, kind: kind),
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
    engine.dispose();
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
