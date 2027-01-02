// Draws the player as a phone, tablet, television and desktop show it, without
// any of them. See README.md.
// ignore_for_file: invalid_use_of_visible_for_testing_member
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:dio/dio.dart';
import 'package:file/local.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/app/services.dart';
import 'package:sentorr/imdb/models.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/player/stream/torrent_playback.dart';
import 'package:sentorr/torrents/models.dart';
import 'package:sentorr/torrents/resolution_models.dart';
import 'package:sentorr/ui/pages/player/picture_view.dart';
import 'package:sentorr/ui/pages/player/player_ui.dart';
import 'package:sentorr/ui/pages/torrent_picker/torrent_option.dart';
import 'package:sentorr/ui/shared/layout/adaptive.dart';

import '../../test/support/fake_imdb.dart';
import '../../test/support/resolver_release.dart';
import '../../test/support/tv.dart';
import '../../test/ui/player_tv_support.dart';

const _devices = [
  (name: 'tv', size: tvSize, input: InputMode.remote),
  (name: 'phone', size: Size(844, 390), input: InputMode.touch),
  (name: 'phone-small', size: Size(740, 360), input: InputMode.touch),
  (name: 'phone-notched', size: Size(792, 360), input: InputMode.touch),
  (name: 'phone-upright', size: Size(390, 844), input: InputMode.touch),
  (name: 'tablet', size: Size(1180, 820), input: InputMode.touch),
  (name: 'tablet-upright', size: Size(820, 1180), input: InputMode.touch),
  (name: 'desktop', size: Size(1280, 800), input: InputMode.pointer),
  (name: 'desktop-wide', size: Size(1680, 1000), input: InputMode.pointer),
  (name: 'desktop-small', size: Size(900, 600), input: InputMode.pointer),
  (name: 'desktop-narrow', size: Size(420, 640), input: InputMode.pointer),
];

final _out = Directory(Platform.environment['OUT'] ?? 'build/player_preview');
final _pictures = [
  ...?Platform.environment['PICTURES']?.split(':').map(File.new),
];

/// Answers every artwork address with one of the pictures given.
class _Artwork extends Fake implements CacheManager {
  @override
  Stream<FileResponse> getFileStream(
    String url, {
    String? key,
    Map<String, String>? headers,
    bool withProgress = false,
  }) => _pictures.isEmpty
      ? Stream.error(StateError('no pictures'))
      : Stream.value(
          FileInfo(
            const LocalFileSystem().file(
              _pictures[url.hashCode % _pictures.length].path,
            ),
            FileSource.Cache,
            DateTime(2100),
            url,
          ),
        );
}

Future<void> _fonts() async {
  final manifest = await rootBundle.loadStructuredData(
    'FontManifest.json',
    (json) async =>
        (const JSONMessageCodec().decodeMessage(
              ByteData.sublistView(Uint8List.fromList(json.codeUnits)),
            ))!
            as List,
  );
  for (final entry in manifest.cast<Map>()) {
    final loader = FontLoader(entry['family'] as String);
    for (final font in (entry['fonts'] as List).cast<Map>()) {
      loader.addFont(rootBundle.load(font['asset'] as String));
    }
    await loader.load();
  }
}

Future<void> _load(File picture) {
  final loaded = Completer<void>();
  FileImage(picture)
      .resolve(ImageConfiguration.empty)
      .addListener(
        ImageStreamListener((_, _) {
          if (!loaded.isCompleted) loaded.complete();
        }, onError: loaded.completeError),
      );
  return loaded.future;
}

Future<void> _shoot(WidgetTester tester, String name) async {
  // Pictures decode outside the test's own time.
  for (var i = 0; i < 4; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 60)),
    );
    await tester.pump(const Duration(milliseconds: 150));
  }
  await tester.runAsync(() async {
    final view = tester.binding.renderViews.first;
    final image = await (view.debugLayer! as OffsetLayer).toImage(
      Offset.zero & view.size,
      pixelRatio: 2,
    );
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    await File('${_out.path}/$name.png')
        .writeAsBytes(bytes!.buffer.asUint8List());
  });
}

const _names = [
  'The Long Way Down',
  'A Quiet Arrangement',
  'Everything You Left Behind',
  'Salt',
  'The Cartographer',
  'Nine Hours to Morning',
];

List<PlaybackItem> _queue() => [
  for (final (i, name) in _names.indexed)
    PlaybackItem(
      title: ImdbTitle(
        id: 'tt10${i + 1}',
        title: name,
        runtimeSeconds: 3120 + i * 60,
        poster: ImdbImage(url: 'https://m.media-amazon.com/images/M/$i.jpg'),
      ),
      series: ImdbTitle(id: 'tt1', title: 'Harbour Lights', typeId: 'tvSeries'),
      season: 2,
      episode: i + 1,
    ),
];

final _torrents = [
  for (var i = 1; i <= 8; i++)
    TorrentCandidate(
      release: release(
        i,
        name: 'Harbour.Lights.S02E02.1080p.WEB-DL.DDP5.1.H.264-GROUP$i',
      ),
      score: 1,
      qualityScore: 1,
      availabilityScore: 1,
      sizeScore: 1,
      requiresFileSelection: false,
    ),
];

/// Episodes and reviews as full as real ones.
class _Imdb extends FakeImdbRepository {
  _Imdb()
    : super(
        trending: [_queue().first.series!],
        seasons: {
          'tt1': [1, 2],
        },
        episodes: {
          for (final season in [1, 2])
            'tt1/$season': [
              for (final item in _queue())
                ImdbEpisode(
                  title: item.title,
                  seasonNumber: season,
                  episodeNumber: item.episode,
                  releaseDate: const ImdbDate(year: 2026, month: 12, day: 25),
                ),
            ],
        },
      );

  @override
  Future<ImdbPage<ImdbReview>> getReviews(
    String id, {
    int limit = 20,
    String? cursor,
    bool hideSpoilers = true,
    bool refresh = false,
    CancelToken? cancelToken,
  }) async => ImdbPage(
    items: [
      for (final (i, name) in _names.indexed)
        ImdbReview(
          id: 'rw$i',
          author: 'viewer_$i',
          title: 'Credit where it is due, $name was great',
          content: 'Every scene earns its place, and nobody hurries it. ' * 9,
          rating: 9 - i,
          upVotes: 120 - i,
          downVotes: 4,
        ),
    ],
  );
}

void main() {
  setUpAll(() async {
    WidgetsApp.debugAllowBannerOverride = false;
    _out.createSync(recursive: true);
    await _fonts();
    if (_pictures.isNotEmpty) {
      PictureView.still = Image.file(
        _pictures.first,
        fit: BoxFit.contain,
        width: double.infinity,
        height: double.infinity,
      );
    }
  });
  tearDownAll(() {
    PictureView.still = null;
    WidgetsApp.debugAllowBannerOverride = true;
  });

  for (final device in _devices) {
    playerTest(device.name, (tester, player) async {
      // Before the player asks for them in the test's own time, where files
      // never arrive.
      await tester.runAsync(() => Future.wait(_pictures.map(_load)));
      await player.open(
        index: 1,
        queue: _queue(),
        size: device.size,
        brightness: Platform.environment['LIGHT'] == null
            ? Brightness.dark
            : Brightness.light,
        input: device.input,
        overrides: [imageCacheProvider.overrideWithValue(_Artwork())],
        imdb: _Imdb(),
      );
      // Status bar, camera and gesture bar, as with full screen off.
      if (device.name == 'phone-notched') {
        tester.view.padding = tester.view.viewPadding = FakeViewPadding(
          top: 40 * tester.view.devicePixelRatio,
          right: 40 * tester.view.devicePixelRatio,
          bottom: 24 * tester.view.devicePixelRatio,
        );
        addTearDown(tester.view.reset);
      }
      player.engine.streaming.status.value = StreamStatus(
        stage: StreamStage.streaming,
        torrent: _torrents.first,
        options: TorrentResolution(
          query: TorrentQuery(title: 'Harbour Lights'),
          candidates: _torrents,
          failures: const [],
        ),
      );
      await player.intro(590, 660);
      player.ui.wake();
      await _shoot(tester, device.name);
      for (final panel in PlayerPanel.values.skip(1)) {
        player.ui.toggle(panel);
        await settleTv(tester);
        await _shoot(tester, '${device.name}-${panel.name}');
        if (panel == PlayerPanel.torrents && device.input.isTouch) {
          await tester.tap(find.byType(TorrentOption).at(1));
          await settleTv(tester);
          await _shoot(tester, '${device.name}-${panel.name}-picked');
        }
        player.ui.closePanel();
        await settleTv(tester);
      }
    });
  }
}
