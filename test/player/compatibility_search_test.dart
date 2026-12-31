import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/player/compatibility_probe.dart';
import 'package:sentorr/player/compatibility_search.dart';
import 'package:sentorr/settings/streaming_settings.dart';

const _auto = VideoCompatibility();
const _hardware = VideoCompatibility(decoder: VideoDecoderMode.hardware);
const _software = VideoCompatibility(decoder: VideoDecoderMode.software);
const _all = CompatibilityClip.values;

void main() {
  /// [autoDrops] frames are lost by Auto, per clip.
  (CompatibilitySearch, List<(VideoCompatibility, List<CompatibilityClip>)>)
  search([Map<CompatibilityClip, int> autoDrops = const {}]) {
    final tested = <(VideoCompatibility, List<CompatibilityClip>)>[];
    return (
      CompatibilitySearch(
        candidates: const [_auto, _hardware, _software],
        stopped: () => false,
        test: (config, order, clips) async {
          tested.add((config, clips));
          return {
            for (final clip in clips)
              clip: CompatibilityResult(
                config: config,
                order: order,
                hardware: config != _software,
                droppedFrames: config == _auto ? autoDrops[clip] ?? 0 : 0,
                patternMismatch: false,
              ),
          };
        },
      ),
      tested,
    );
  }

  test('stops at Auto when nothing could play better', () async {
    final (finder, tested) = search();
    final (best, clips) = (await finder.next())!;
    expect(best.config, _auto);
    expect(clips, _all);
    expect(tested, hasLength(1));
    clips.forEach(finder.accept);
    expect(await finder.next(), isNull);
    expect(tested, hasLength(1));
  });

  test('goes on with only the formats Auto struggled with', () async {
    final (finder, tested) = search({CompatibilityClip.av1: 20});
    final (best, clips) = (await finder.next())!;
    expect(best.config, _auto);
    expect(clips, isNot(contains(CompatibilityClip.av1)));
    expect(tested, hasLength(2));
    expect(tested.last.$1, _hardware);
    expect(tested.last.$2, [CompatibilityClip.av1]);
    clips.forEach(finder.accept);
    final (second, rest) = (await finder.next())!;
    expect(second.config, _hardware);
    expect(rest, [CompatibilityClip.av1]);
  });

  test('a rejected picture resumes the search until none is left', () async {
    final (finder, tested) = search();
    for (final (count, config) in [_auto, _hardware, _software].indexed) {
      final (best, clips) = (await finder.next())!;
      expect(best.config, config);
      expect(tested, hasLength(count + 1));
      clips.forEach(finder.reject);
    }
    expect(await finder.next(), isNull);
  });
}
