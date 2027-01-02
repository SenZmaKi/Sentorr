import 'package:media_kit_video/media_kit_video.dart';
import 'package:sentorr/player/buffering.dart';
import 'package:sentorr/player/cache_ranges.dart';
import 'package:sentorr/player/picture.dart';
import 'package:sentorr/player/playback_events.dart';
import 'package:sentorr/player/preview/controller.dart';
import 'package:sentorr/player/sound.dart';
import 'package:sentorr/player/subtitle_rendering.dart';
import 'package:sentorr/player/track_delay.dart';
import 'package:sentorr/player/volume.dart';
import 'package:sentorr/settings/models.dart';

import 'tv_engine.dart';
import 'warm_engine.dart';

/// A [WarmTestEngine] with the rest that a player page looks at.
class PageEngine extends WarmTestEngine {
  final _page = TvEngine();

  @override
  VideoController get video => _page.video;
  @override
  PlaybackCacheRanges get cacheRanges => _page.cacheRanges;
  @override
  PreviewController get previews => _page.previews;
  @override
  PlaybackVolume get volume => _page.volume;
  @override
  TrackDelay get delay => _page.delay;
  @override
  PlaybackPicture get picture => _page.picture;
  @override
  PlaybackSound get sound => _page.sound;
  @override
  SubtitleRendering get subtitleRendering => _page.subtitleRendering;
  @override
  PlaybackBuffering get buffering => _page.buffering;
  @override
  PlaybackEvents get events => _page.events;
  @override
  VideoFormat? get videoFormat => null;
  @override
  bool get usingVideoFallback => false;
  @override
  bool get supportsFrameCapture => false;
  @override
  VideoCompatibility get currentVideoCompatibility =>
      _page.currentVideoCompatibility;
  @override
  VideoCompatibility preferredVideoCompatibility(VideoFormat? format) =>
      _page.preferredVideoCompatibility(format);
  @override
  Future<VideoDecoderMode?> activeVideoDecoder() async => null;

  @override
  Future<void> dispose() async {
    if (!disposed) await _page.dispose();
    await super.dispose();
  }
}
