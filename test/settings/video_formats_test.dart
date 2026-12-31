import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/player/compatibility_result.dart';
import 'package:sentorr/settings/models.dart';

const _auto = VideoCompatibility();
const _software = VideoCompatibility(decoder: VideoDecoderMode.software);
const _copy = VideoCompatibility(decoder: VideoDecoderMode.copyBack);

void main() {
  test('reads the format from mpv, and HEVC depth from its profile', () {
    expect(VideoFormat.of('h264', profile: 'High 10'), VideoFormat.h264);
    expect(VideoFormat.of('av1'), VideoFormat.av1);
    expect(VideoFormat.of('vp9'), VideoFormat.vp9);
    expect(VideoFormat.of('mpeg4'), isNull);
    expect(VideoFormat.of('hevc', profile: 'Main'), VideoFormat.hevc);
    expect(VideoFormat.of('hevc', profile: 'Main 10'), VideoFormat.hevc10);
    expect(
      VideoFormat.of('hevc', profile: 'Main', releaseName: 'Film 10bit'),
      VideoFormat.hevc,
    );
  });

  test('a release name hints at HEVC depth until the profile is known', () {
    for (final name in [
      'Film.2024.1080p.WEB.10bit.x265',
      'Film 2024 2160p HDR10+ x265',
      'Film.2024.2160p.DV.HEVC',
      'Film Main 10 HEVC',
    ]) {
      expect(
        VideoFormat.of('hevc', releaseName: name),
        VideoFormat.hevc10,
        reason: name,
      );
    }
    for (final name in ['Film.2010.1080p.x265', 'Film HDRip x265', null]) {
      expect(
        VideoFormat.of('hevc', releaseName: name),
        VideoFormat.hevc,
        reason: name,
      );
    }
  });

  test('formats follow the default until they have their own choice', () {
    final settings = const StreamingSettings()
        .withVideoCompatibility(null, _copy)
        .withVideoCompatibility(VideoFormat.av1, _software);
    expect(settings.videoCompatibilityFor(VideoFormat.av1), _software);
    expect(settings.videoCompatibilityFor(VideoFormat.hevc), _copy);
    expect(settings.videoCompatibilityFor(null), _copy);

    final restored = AppSettings.fromJson(
      const AppSettings().copyWith(streaming: settings).toJson(),
    ).streaming;
    expect(restored.videoFormats, settings.videoFormats);
    expect(restored.videoCompatibility, _copy);

    final cleared = settings.videoFormats.set(VideoFormat.av1, null);
    expect(cleared, const VideoFormatOverrides());
  });

  test('older and malformed settings have no format choices', () {
    expect(AppSettings.fromJson({}).streaming.videoFormats.isEmpty, isTrue);
    expect(
      VideoFormatOverrides.fromJson({'av1': 3, 'mystery': {}}).isEmpty,
      isTrue,
    );
  });

  test('detection saves the common choice and only what differs', () {
    final saved = withDetectedFormats(const StreamingSettings(), {
      VideoFormat.h264: _auto,
      VideoFormat.hevc: _auto,
      VideoFormat.av1: _software,
    });
    expect(saved.videoCompatibility, _auto);
    expect(saved.videoFormats.length, 1);
    expect(saved.videoCompatibilityFor(VideoFormat.av1), _software);
  });

  test('an unconfirmed format keeps playing as before', () {
    final saved = withDetectedFormats(
      const StreamingSettings(videoCompatibility: _copy),
      {VideoFormat.h264: _auto, VideoFormat.hevc: _auto},
    );
    expect(saved.videoCompatibility, _auto);
    expect(saved.videoCompatibilityFor(VideoFormat.vp9), _copy);
  });
}
