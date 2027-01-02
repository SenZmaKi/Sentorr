import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:sentorr/player/session.dart';
import 'package:sentorr/player/stream/subtitle_store.dart';
import 'package:sentorr/settings/notifier.dart';
import 'package:sentorr/settings/subtitle_style.dart';
import 'package:sentorr/settings/video_compatibility.dart';
import 'package:sentorr/ui/pages/player/captions_view.dart';
import 'package:sentorr/ui/pages/player/player_ui.dart';
import 'package:sentorr/ui/pages/player/subtitle_picker.dart';

import '../support/fake_playback.dart';
import '../support/tv.dart';
import 'player_tv_support.dart';

/// Answers with [answer], counting how often it was asked.
class _Picker extends FilePicker {
  _Picker(this.answer);
  final Future<FilePickerResult?> Function() answer;
  int asked = 0;

  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    bool allowCompression = true,
    int compressionQuality = 30,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
  }) {
    asked++;
    return answer();
  }
}

void main() {
  setUpAll(loadTvFonts);

  playerTest('a remote changes how captions look, and puts it back', (
    tester,
    player,
  ) async {
    await player.openAndWatch();
    SubtitleStyle style() =>
        player.container.read(settingsProvider).streaming.subtitleStyle;
    player.ui.openSettings(PlayerSettingsPage.subtitleOptions);
    await settleTv(tester);
    expect(find.text('Reset appearance'), findsNothing);

    /// Down to the row holding [label], then along it.
    Future<void> to(String label) async {
      for (var down = 0; down < 12; down++) {
        for (var along = 0; along < 3; along++) {
          if (focusedLabel() == label) return;
          await press(tester, Remote.right);
        }
        await press(tester, Remote.down);
      }
      fail('$label was not reached; at ${focusedLabel()}');
    }

    await to('Larger subtitles');
    await press(tester, Remote.select, times: 2);
    await to('Raise subtitles');
    await press(tester, Remote.select);
    await to('Outline');
    await press(tester, Remote.select);
    const changed = SubtitleStyle(
      scale: 120,
      position: 95,
      background: SubtitleBackground.outline,
    );
    expect(style(), changed);
    expect(
      tester.widget<CaptionsView>(find.byType(CaptionsView)).style,
      changed,
    );
    expect(find.text('120%'), findsOneWidget);
    expect(find.text('+5%'), findsOneWidget);
    await expectRemoteReachesAll(tester);
    await to('Reset appearance');
    await press(tester, Remote.select);
    expect(style(), const SubtitleStyle());
    expect(find.text('Reset appearance'), findsNothing);
    expectFocusVisible();
  });

  /// Chooses an embedded track of [codec].
  void choose(TvPlayer player, String codec) {
    final track = SubtitleTrack('2', null, 'eng', codec: codec);
    final playback = player.playback;
    playback.state = playback.state.copyWith(tracks: Tracks(subtitle: [track]));
    player.engine.streaming.subtitles
      ..opened()
      ..chooseTrack(track);
  }

  playerTest('picture subtitles offer only what reaches them', (
    tester,
    player,
  ) async {
    await player.openAndWatch();
    choose(player, 'hdmv_pgs_subtitle');
    player.ui.openSettings(PlayerSettingsPage.subtitleOptions);
    await settleTv(tester);
    expect(find.byType(CaptionsView), findsNothing);
    expect(find.text('Size'), findsOneWidget);
    expect(find.text('Position'), findsOneWidget);
    expect(find.text('Background'), findsNothing);
    expect(find.text('Renderer'), findsNothing);
    choose(player, 'ass');
    await settleTv(tester);
    expect(find.text('Background'), findsNothing);
    expect(find.text('Auto (Native)'), findsOneWidget);
  });

  playerTest('Direct surface offers GPU for picture subtitles', (
    tester,
    player,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    try {
      await player.openAndWatch();
      await player.engine.updateVideoCompatibility(
        const VideoCompatibility(renderer: VideoRendererMode.directSurface),
      );
      choose(player, 'hdmv_pgs_subtitle');
      player.ui.openSettings(PlayerSettingsPage.subtitles);
      await settleTv(tester);
      await expectRemoteReachesAll(tester);
      await tester.tap(find.text('Use GPU for this video'));
      await settleTv(tester);
      expect(
        player.engine.currentVideoCompatibility.renderer,
        VideoRendererMode.gpu,
      );
      expect(find.text('Use GPU for this video'), findsNothing);
      expectFocusVisible();
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  playerTest('a television does not offer to load a file', (
    tester,
    player,
  ) async {
    await player.openAndWatch();
    player.ui.openSettings(PlayerSettingsPage.subtitles);
    await settleTv(tester);
    expect(find.text('Subtitle options'), findsOneWidget);
    expect(find.textContaining('Load subtitle'), findsNothing);
  });

  group('loading a file', () {
    /// Asks twice at once, as a double press would, and picks [answer].
    Future<_Picker> pick(
      WidgetTester tester,
      TvPlayer player,
      Future<FilePickerResult?> Function() answer,
    ) async {
      final folder = Directory.systemTemp.createTempSync('sentorr-pick-');
      addTearDown(() => folder.deleteSync(recursive: true));
      final picker = _Picker(answer);
      FilePicker.platform = picker;
      final choose = SubtitlePicker(
        player.engine.streaming.subtitles,
        player.container.read(playerSessionProvider.notifier),
        player.ui,
      );
      await tester.runAsync(() async {
        final store = SubtitleStore(folder);
        await Future.wait([choose.choose(store), choose.choose(store)]);
        await settlePlayback();
      });
      await settleTv(tester);
      return picker;
    }

    PlatformFile file(String name) => PlatformFile(
      name: name,
      size: 4,
      bytes: Uint8List.fromList('text'.codeUnits),
    );

    playerTest('lists and shows it, asking once', (tester, player) async {
      await player.openAndWatch();
      player.engine.streaming.subtitles.opened();
      final picker = await pick(
        tester,
        player,
        () async => FilePickerResult([file('Mine.srt')]),
      );
      expect(picker.asked, 1);
      final captions = player.engine.streaming.subtitles;
      expect(captions.selected!.label, 'Mine');
      expect(captions.enabled, isTrue);
      expect(player.playback.state.playing, isTrue);
      player.ui.openSettings(PlayerSettingsPage.subtitles);
      await settleTv(tester);
      expect(focusedLabel(), 'Mine');
    });

    playerTest('cancelling changes nothing', (tester, player) async {
      await player.openAndWatch();
      await pick(tester, player, () async => null);
      expect(player.engine.streaming.subtitles.files, isEmpty);
      expect(player.ui.feedback, isNull);
    });

    playerTest('leaves the next video alone', (tester, player) async {
      await player.openAndWatch();
      await pick(tester, player, () async {
        player.container.read(playerSessionProvider.notifier).next();
        return FilePickerResult([file('Mine.srt')]);
      });
      expect(player.engine.streaming.subtitles.files, isEmpty);
    });

    playerTest('says what went wrong', (tester, player) async {
      await player.openAndWatch();
      await pick(
        tester,
        player,
        () async => FilePickerResult([file('Mine.sup')]),
      );
      expect(player.ui.feedback!.label, contains('supported'));
      await pick(
        tester,
        player,
        () async => throw PlatformException(code: 'invalid_format_type'),
      );
      expect(player.ui.feedback!.label, contains('file picker'));
      expect(player.engine.streaming.subtitles.files, isEmpty);
    });
  });
}
