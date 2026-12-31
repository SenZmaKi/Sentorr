import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logging/logging.dart';
import 'package:media_kit/media_kit.dart';
import 'package:sentorr/player/sound.dart';
import 'package:sentorr/settings/sound_settings.dart';
import 'package:sentorr/shared/ffmpeg/muxers.dart';

/// Uses the production macOS libmpv without a window or audible sound.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final library = File(
    'build/macos/Build/Products/Debug/Sentorr.app/Contents/Frameworks/Mpv.framework/Mpv',
  );
  final media = Directory('tool/codec_lab/assets/media');
  final surround = File('${media.path}/ac3_51.mkv');
  final tracks = File('${media.path}/tracks_subtitles.mkv');
  final skip =
      !Platform.isMacOS ||
      !library.existsSync() ||
      !surround.existsSync() ||
      !tracks.existsSync();

  late Player player;
  late NativePlayer native;
  late PlaybackSound sound;
  late List<String> logs;

  Future<void> until(Future<bool> Function() ready, String what) async {
    final clock = Stopwatch()..start();
    while (!await ready()) {
      if (clock.elapsed > const Duration(seconds: 8)) fail('Never: $what');
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
  }

  Future<void> plays(String what) async {
    final from = player.state.position;
    await until(
      () async =>
          player.state.position > from + const Duration(milliseconds: 300) &&
          (await native.getProperty('current-ao')) == 'null',
      what,
    );
  }

  Future<void> open(File file) async {
    await player.open(Media(file.absolute.uri.toString()));
    await until(
      () async => player.state.position > const Duration(milliseconds: 200),
      'playing ${file.path}',
    );
  }

  Future<int> outputChannels() async {
    final json = await native.getProperty('audio-out-params');
    return json.isEmpty ? 0 : (jsonDecode(json) as Map)['channel-count'] as int;
  }

  Future<void> start([SoundSettings settings = const SoundSettings()]) async {
    _loadFrameworks(library.absolute.parent.parent);
    MediaKit.ensureInitialized(libmpv: library.absolute.path);
    logs = [];
    final records = Logger.root.onRecord
        .where((r) => r.loggerName == 'sentorr.player.sound')
        .listen((r) => logs.add(r.message));
    addTearDown(records.cancel);
    player = Player(
      configuration: const PlayerConfiguration(logLevel: MPVLogLevel.warn),
    );
    native = player.platform as NativePlayer;
    addTearDown(player.dispose);
    final lines = player.stream.log.listen((l) {
      // An unknown `osc` option and mkv's file cache, neither about sound.
      if (l.level == 'error' && !{'media_kit', 'mkv'}.contains(l.prefix)) {
        logs.add('${l.prefix}: ${l.text}');
      }
    });
    addTearDown(lines.cancel);
    await native.setProperty('ao', 'null');
    await native.setProperty('vo', 'null');
    await native.setProperty('vid', 'auto');
    await native.setProperty('loop-file', 'inf');
    sound = PlaybackSound(
      player,
      settings,
      null,
      platform: TargetPlatform.macOS,
      spdif: () => true,
    );
    addTearDown(sound.dispose);
    await sound.initialize();
  }

  Future<String> filters() => native.getProperty('af');

  test('Night mode comes and goes without disturbing playback', () async {
    await start();
    await open(surround);
    await native.command(['af', 'add', '@other:lavfi=[volume=1]']);
    await sound.setNightMode(true);
    expect(await filters(), allOf(contains('@night'), contains('@other')));
    expect(await filters(), contains('acompressor'));
    await plays('with Night mode');

    await player.setRate(1.5);
    await plays('faster');
    expect(await filters(), contains('@night'));
    await player.setRate(1);

    await player.setAudioTrack(AudioTrack.no());
    await player.setAudioTrack(AudioTrack.auto());
    await until(
      () async => await native.getProperty('aid') != 'no',
      'the track again',
    );
    await plays('after switching track');
    await open(tracks);
    expect(await filters(), contains('@night'));
    await plays('the next file');

    await sound.setNightMode(false);
    expect(await filters(), isNot(contains('@night')));
    expect(await filters(), contains('@other'));
    await plays('without Night mode');
    expect(logs, isEmpty);
  }, skip: skip);

  test('Stereo mixes down, and Auto returns to surround at once', () async {
    await start();
    await native.setProperty('ao-null-format', 's16');
    await open(surround);
    await until(() async => await outputChannels() == 6, 'surround');
    await sound.setChannels(SoundChannels.stereo);
    await until(() async => await outputChannels() == 2, 'stereo');
    await sound.setChannels(SoundChannels.auto);
    await until(() async => await outputChannels() == 6, 'surround again');
    await plays('on Auto');
    expect(logs, isEmpty);
  }, skip: skip);

  // The bundled FFmpeg has no S/PDIF muxer yet, so this waits for one that does.
  test('passthrough gives way to anything that changes the sound', () async {
    await start(const SoundSettings(channels: SoundChannels.passthrough));
    await open(surround);
    Future<bool> untouched() async =>
        (await native.getProperty('audio-params')).contains('spdif');
    await until(untouched, 'passed through');
    await sound.setNightMode(true);
    await until(() async => !await untouched(), 'decoded for Night mode');
    await plays('with Night mode');
    await sound.setNightMode(false);
    await until(untouched, 'passed through again');
    await player.setVolume(50);
    await until(() async => !await untouched(), 'decoded for the volume');
    await player.setVolume(100);
    await until(untouched, 'passed through at 100%');
    await player.setRate(1.25);
    await until(() async => !await untouched(), 'decoded for the speed');
    await player.setRate(1);
    await until(untouched, 'passed through at normal speed');
    await sound.stopPassthrough();
    await until(() async => !await untouched(), 'decoded to close');
    expect(logs, isEmpty);
  }, skip: skip || !_hasSpdif(library));

  test('a missing output is known before anything plays', () async {
    const gone = SoundDevice('coreaudio/gone', 'Gone speakers');
    await start(const SoundSettings(device: gone));
    // Lists this Mac's outputs, however few.
    expect(player.state.audioDevices, isNotEmpty);
    // Each once, though CoreAudio and AVFoundation both list them.
    expect(
      sound.devices.map((d) => d.name),
      everyElement(startsWith('coreaudio/')),
    );
    expect(await native.getProperty('audio-device'), 'auto');
    expect(sound.deviceMissing, isTrue);
    expect(logs.single, contains('Gone speakers is not connected'));
  }, skip: skip);

  test('sound returns after an output that would not open', () async {
    await start();
    await native.setProperty('ao-pcm-file', '/nonexistent/out.wav');
    await native.setProperty('ao', 'pcm');
    await player.open(Media(surround.absolute.uri.toString()));
    await until(
      () async =>
          player.state.tracks.audio.length > 2 &&
          await native.getProperty('aid') == 'no',
      'the track dropped',
    );
    await native.setProperty('ao', 'null');
    await sound.setDevice(player.state.audioDevices.map(_device).last);
    await until(
      () async => await native.getProperty('aid') != 'no',
      'the track again',
    );
    await plays('through the new output');
  }, skip: skip);
}

SoundDevice _device(AudioDevice d) => SoundDevice(d.name, d.description);

bool _hasSpdif(File libmpv) {
  final frameworks = libmpv.absolute.parent.parent;
  _loadFrameworks(frameworks);
  return ffmpegHasMuxer(
    'spdif',
    library: '${frameworks.path}/Avformat.framework/Avformat',
  );
}

/// Loads the app's frameworks in whatever order their dependencies allow.
void _loadFrameworks(Directory directory) {
  final pending = [
    for (final entry in directory.listSync())
      if (entry.path.endsWith('.framework') && !entry.path.contains('Flutter'))
        '${entry.path}/${entry.uri.pathSegments.lastWhere((p) => p.isNotEmpty).replaceAll('.framework', '')}',
  ];
  for (var before = -1; before != pending.length;) {
    before = pending.length;
    pending.removeWhere((path) {
      try {
        DynamicLibrary.open(path);
        return true;
      } on Object {
        return false;
      }
    });
  }
}
