import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:sentorr/player/stream/subtitles.dart';
import 'package:sentorr/player/subtitle_rendering.dart';
import 'package:sentorr/settings/subtitle_style.dart';
import 'package:torrent_stream/torrent_stream.dart';

/// Draws subtitles over a real frame with the production macOS libmpv, and
/// looks at where they land.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const library =
      'build/macos/Build/Products/Debug/Sentorr.app/'
      'Contents/Frameworks/Mpv.framework/Mpv';
  const media = 'tool/codec_lab/assets/media';
  final available =
      Platform.isMacOS &&
      File(library).existsSync() &&
      File('$media/bbb_h264.mp4').existsSync();
  test(
    'mpv draws picture and styled subtitles, where the viewer puts them',
    () async {
      _loadFrameworks(File(library).absolute.parent.parent);
      MediaKit.ensureInitialized(libmpv: File(library).absolute.path);
      final folder = await Directory.systemTemp.createTemp('sentorr-sup-');
      final player = Player();
      final native = player.platform as NativePlayer;
      final captions = PlaybackSubtitles(player);
      var style = const SubtitleStyle();
      final rendering = SubtitleRendering(
        player,
        captions,
        direct: () => false,
        style: () => style,
      );
      Future<Uint8List> frame({required bool subtitles}) async {
        await Future<void>.delayed(const Duration(milliseconds: 300));
        return (await native.screenshot(
          format: null,
          includeLibassSubtitles: subtitles,
        ))!;
      }

      /// The rows subtitles change, from 0 at the top to 1; null for none.
      Future<(double, double)?> drawn() async {
        final plain = await frame(subtitles: false);
        final shown = await frame(subtitles: true);
        final height = player.state.height!;
        final stride = plain.length ~/ height;
        int? first, last;
        for (var y = 0; y < height; y++) {
          for (var x = 0; x < stride; x++) {
            final i = y * stride + x;
            if (x % 4 != 3 && (plain[i] - shown[i]).abs() > 24) {
              first ??= y;
              last = y;
              break;
            }
          }
        }
        return first == null ? null : (first / height, last! / height);
      }

      Future<void> show(File file) async {
        captions.files = [
          SubtitleDownload(
            TorrentStreamFile(
              index: 1,
              path: file.path,
              length: file.lengthSync(),
              isPadFile: false,
            ),
            bytes: file.lengthSync(),
            path: file.absolute.path,
          ),
        ];
        captions.chooseFile(1);
        final clock = Stopwatch()..start();
        while (!captions.visible) {
          if (clock.elapsed > const Duration(seconds: 8)) {
            throw StateError('Subtitles were not attached');
          }
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
      }

      try {
        await native.setProperty('ao', 'null');
        await native.setProperty('vo', 'null');
        await native.setProperty('hwdec', 'no');
        await native.setProperty('vid', 'auto');
        await player.open(
          Media(File('$media/bbb_h264.mp4').absolute.uri.toString()),
          play: false,
        );
        await player.stream.width.firstWhere((w) => (w ?? 0) > 0);
        await player.seek(const Duration(seconds: 2));
        captions.opened();

        final sup = File('${folder.path}/pictures.sup');
        await sup.writeAsBytes(_pictureSubtitles());
        await show(sup);
        expect(rendering.output, SubtitleOutput.native);
        final usual = (await drawn())!;
        expect(usual.$1, closeTo(0.8, 0.03));

        style = const SubtitleStyle(position: 70);
        rendering.update();
        final raised = (await drawn())!;
        expect(raised.$1, closeTo(usual.$1 - 0.3, 0.03));

        style = const SubtitleStyle(scale: 200);
        rendering.update();
        final larger = (await drawn())!;
        expect(larger.$2 - larger.$1, greaterThan((usual.$2 - usual.$1) * 1.6));

        captions.off();
        expect(await drawn(), isNull);

        style = const SubtitleStyle();
        await show(File('$media/styled.ass'));
        expect(rendering.output, SubtitleOutput.native);
        expect(await drawn(), isNotNull);
        for (final name in [
          'sub-border-style',
          'sub-back-color',
          'sub-font-size',
          'sub-ass',
        ]) {
          expect(await native.getProperty(name), isNotEmpty, reason: name);
        }
        expect(await native.getProperty('sub-border-style'), 'background-box');
      } finally {
        await rendering.dispose();
        await captions.reset();
        captions.dispose();
        await player.dispose();
        await folder.delete(recursive: true);
      }
    },
    skip: available ? false : 'Requires the built macOS runner and bundled mpv',
    timeout: const Timeout(Duration(seconds: 45)),
  );
}

/// A PGS stream: one white 400 by 60 box at 80% of a 1280 by 720 picture,
/// from the start to a minute in.
Uint8List _pictureSubtitles() {
  const width = 400, height = 60, left = 440, top = 576;
  List<int> word(int n) => [n >> 8 & 255, n & 255];
  final out = BytesBuilder();
  void segment(int seconds, int type, List<int> data) {
    final pts = seconds * 90000;
    out.add([
      0x50, 0x47, //
      pts >> 24 & 255, pts >> 16 & 255, pts >> 8 & 255, pts & 255,
      0, 0, 0, 0, type, ...word(data.length), ...data,
    ]);
  }

  List<int> composition(int number, {required bool shown}) => [
    ...word(1280), ...word(720), 0x10, ...word(number), //
    0x80, 0, 0, shown ? 1 : 0,
    if (shown) ...[0, 0, 0, 0, ...word(left), ...word(top)],
  ];
  final window = [
    1, 0, ...word(left), ...word(top), ...word(width), ...word(height), //
  ];
  final line = [0, 0xC0 | width >> 8, width & 255, 1, 0, 0];
  final pixels = [for (var y = 0; y < height; y++) ...line];
  final length = pixels.length + 4;
  segment(0, 0x16, composition(0, shown: true));
  segment(0, 0x17, window);
  segment(0, 0x14, [0, 0, 1, 235, 128, 128, 255]);
  segment(0, 0x15, [
    0, 0, 0, 0xC0, length >> 16, ...word(length), //
    ...word(width), ...word(height), ...pixels,
  ]);
  segment(0, 0x80, const []);
  segment(60, 0x16, composition(1, shown: false));
  segment(60, 0x17, window);
  segment(60, 0x80, const []);
  return out.toBytes();
}

// flutter_tester does not carry the app runner's framework rpaths. Preload the
// bundled dependencies by absolute path, resolving their dependency order.
void _loadFrameworks(Directory directory) {
  const dependencies = {
    'Mpv',
    'Ass',
    'Avcodec',
    'Avfilter',
    'Avformat',
    'Avutil',
    'Swresample',
    'Swscale',
    'Uchardet',
    'Dav1d',
    'Freetype',
    'Fribidi',
    'Harfbuzz',
    'Png16',
    'Mbedcrypto',
    'Mbedtls',
    'Mbedx509',
    'Xml2',
  };
  final pending = directory
      .listSync()
      .whereType<Directory>()
      .where(
        (entry) =>
            dependencies.any((name) => entry.path.endsWith('/$name.framework')),
      )
      .map((entry) {
        final name = entry.uri.pathSegments
            .where((part) => part.isNotEmpty)
            .last;
        return '${entry.path}/${name.substring(0, name.length - '.framework'.length)}';
      })
      .toList();
  while (pending.isNotEmpty) {
    final before = pending.length;
    pending.removeWhere((path) {
      try {
        DynamicLibrary.open(path);
        return true;
      } on Object {
        return false;
      }
    });
    if (before == pending.length) break;
  }
}
