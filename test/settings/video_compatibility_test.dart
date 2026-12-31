import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/settings/models.dart';

void main() {
  const android = TargetPlatform.android;
  const automatic = VideoCompatibility();

  test('old settings keep default playback and malformed fields recover', () {
    expect(AppSettings.fromJson({}).streaming.videoCompatibility, automatic);
    for (final invalid in [
      null,
      3,
      'hardware',
      {'decoder': 'unknown'},
    ]) {
      expect(VideoCompatibility.fromJson(invalid), automatic);
    }
    expect(
      VideoCompatibility.fromJson({
        'decoder': 'software',
        'renderer': 'unknown',
      }),
      const VideoCompatibility(decoder: VideoDecoderMode.software),
    );
  });

  test(
    'saved configuration survives unrelated playback and settings changes',
    () {
      const selected = VideoCompatibility(
        decoder: VideoDecoderMode.hardware,
        renderer: VideoRendererMode.directSurface,
      );
      final settings = const AppSettings().copyWith(
        streaming: const StreamingSettings()
            .copyWith(videoCompatibility: selected)
            .copyWith(downloadAheadMinutes: 12),
      );
      final restored = AppSettings.fromJson(settings.toJson());
      expect(restored.streaming.videoCompatibility, selected);
      expect(restored.streaming.downloadAheadMinutes, 12);
    },
  );

  test('Android modes resolve to MediaKit-compatible mpv properties', () {
    final defaults = automatic.resolve(platform: android);
    expect(defaults.vo, 'gpu');
    expect(defaults.hwdec, isNull);
    expect(defaults.effectiveHwdec(android), 'auto-safe');
    for (final entry in {
      VideoDecoderMode.hardware: 'mediacodec',
      VideoDecoderMode.copyBack: 'mediacodec-copy',
      VideoDecoderMode.software: 'no',
    }.entries) {
      final config = automatic
          .copyWith(decoder: entry.key)
          .resolve(platform: android);
      expect(config.vo, 'gpu');
      expect(config.hwdec, entry.value);
    }
    final surface = automatic
        .copyWith(renderer: VideoRendererMode.directSurface)
        .resolve(platform: android);
    expect(surface.vo, 'mediacodec_embed');
    expect(surface.hwdec, 'mediacodec');
  });

  test('direct surface is only offered with compatible hardware decoding', () {
    final software = automatic.copyWith(decoder: VideoDecoderMode.software);
    final direct = software.copyWith(renderer: VideoRendererMode.directSurface);
    expect(direct.decoder, VideoDecoderMode.hardware);
    expect(direct.renderer, VideoRendererMode.directSurface);
    expect(
      direct.copyWith(decoder: VideoDecoderMode.copyBack).renderer,
      VideoRendererMode.auto,
    );
    expect(
      VideoCompatibility.decoders(platform: android, renderer: direct.renderer),
      [VideoDecoderMode.auto, VideoDecoderMode.hardware],
    );
  });

  test('desktop settings preserve MediaKit texture rendering', () {
    for (final platform in [
      TargetPlatform.macOS,
      TargetPlatform.windows,
      TargetPlatform.linux,
    ]) {
      expect(VideoCompatibility.renderers(platform: platform), [
        VideoRendererMode.auto,
      ]);
      final copied = const VideoCompatibility(
        decoder: VideoDecoderMode.hardware,
        renderer: VideoRendererMode.directSurface,
      ).normalized(platform: platform);
      expect(copied.renderer, VideoRendererMode.auto);
      expect(copied.resolve(platform: platform).vo, 'libmpv');
      expect(
        copied.resolve(platform: platform).effectiveHwdec(platform),
        switch (platform) {
          TargetPlatform.macOS => 'videotoolbox',
          TargetPlatform.windows => 'd3d11va',
          _ => 'auto',
        },
      );
      expect(
        VideoCompatibility.decoders(platform: platform)
            .contains(VideoDecoderMode.hardware),
        platform != TargetPlatform.linux,
      );
      expect(
        copied.decoder,
        platform == TargetPlatform.linux
            ? VideoDecoderMode.auto
            : VideoDecoderMode.hardware,
      );
      expect(
        automatic.resolve(platform: platform).effectiveHwdec(platform),
        'auto',
      );
      expect(
        automatic
            .copyWith(decoder: VideoDecoderMode.copyBack)
            .resolve(platform: platform)
            .hwdec,
        'auto-copy',
      );
    }
  });

  test(
    'compatibility test has distinct usable candidates in preference order',
    () {
      for (final platform in [
        android,
        TargetPlatform.macOS,
        TargetPlatform.windows,
        TargetPlatform.linux,
      ]) {
        final candidates = VideoCompatibility.candidates(platform: platform);
        expect(candidates.first, automatic);
        expect(candidates.last.decoder, VideoDecoderMode.software);
        final native = candidates.map((candidate) {
          final config = candidate.resolve(platform: platform);
          return (config.vo, config.effectiveHwdec(platform));
        }).toList();
        expect(native.toSet(), hasLength(native.length));
        expect(
          native.any((config) => config.$1 == 'mediacodec_embed'),
          platform == android,
        );
      }
    },
  );

  test('Auto uses Direct surface on Android TV unless told otherwise', () {
    VideoNativeConfiguration on(VideoCompatibility config, {bool tv = true}) =>
        config.resolve(platform: android, tv: tv);
    expect(on(automatic).isDirect, isTrue);
    expect(on(automatic, tv: false).isDirect, isFalse);
    expect(
      on(const VideoCompatibility(renderer: VideoRendererMode.gpu)).isDirect,
      isFalse,
    );
    // These cannot feed the surface, so choosing them leaves it.
    for (final decoder in [
      VideoDecoderMode.software,
      VideoDecoderMode.copyBack,
    ]) {
      expect(on(VideoCompatibility(decoder: decoder)).vo, 'gpu');
    }
    final candidates = VideoCompatibility.candidates(
      platform: android,
      tv: true,
    ).map((c) => c.resolve(platform: android, tv: true)).toList();
    expect(candidates.first.isDirect, isTrue);
    expect(
      candidates.any((c) => c.vo == 'gpu' && c.hwdec == 'mediacodec'),
      isTrue,
    );
  });

  test('Auto says what it comes down to', () {
    expect(autoLabel('Auto', true, 'Hardware'), 'Auto (Hardware)');
    expect(autoLabel('Auto', true, null), 'Auto');
    expect(autoLabel('Software', false, 'Hardware'), 'Software');
    expect(decoderModeOf(''), isNull);
    expect(decoderModeOf('no'), VideoDecoderMode.software);
    expect(decoderModeOf('mediacodec-copy'), VideoDecoderMode.copyBack);
    expect(decoderModeOf('videotoolbox'), VideoDecoderMode.hardware);
  });

  test('only MediaCodec surfaces cannot be deinterlaced', () {
    bool can(
      VideoCompatibility c,
      TargetPlatform platform, {
      bool tv = false,
    }) => c.resolve(platform: platform, tv: tv).canDeinterlace;
    const auto = VideoCompatibility();
    const hardware = VideoCompatibility(decoder: VideoDecoderMode.hardware);
    const copy = VideoCompatibility(decoder: VideoDecoderMode.copyBack);
    const android = TargetPlatform.android;
    expect(can(auto, android), isTrue);
    expect(can(auto, android, tv: true), isFalse);
    expect(can(hardware, android), isFalse);
    expect(can(copy, android, tv: true), isTrue);
    expect(can(hardware, TargetPlatform.macOS), isTrue);
    expect(can(hardware, TargetPlatform.windows), isTrue);
  });
}
