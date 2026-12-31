import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/player/picture.dart';
import 'package:sentorr/player/stream/stream_status.dart';
import 'package:sentorr/settings/picture_settings.dart';
import 'package:sentorr/settings/playback_preferences.dart';

void main() {
  late ValueNotifier<StreamStatus?> status;
  late List<PlaybackPreferences Function(PlaybackPreferences)> saves;
  late PlaybackPicture picture;
  String? title;
  var deinterlaced = 0, told = 0;

  setUp(() {
    status = ValueNotifier(null);
    saves = [];
    title = null;
    deinterlaced = told = 0;
    picture = PlaybackPicture(
      status,
      titleId: () => title,
      save: saves.add,
      onDeinterlacing: () => deinterlaced++,
    )..addListener(() => told++);
  });
  tearDown(() {
    picture.dispose();
    status.dispose();
  });

  test('a title keeps its own shape and zoom', () {
    picture.setAspect(PictureAspect.fourThree);
    expect(saves, isEmpty, reason: 'nothing is open');
    title = 'tt1';
    status.value = const StreamStatus(stage: StreamStage.finding);
    expect(told, 1);
    picture
      ..setAspect(PictureAspect.fourThree)
      ..setZoom(900);
    expect(
      picture.title,
      const TitlePicture(aspect: PictureAspect.fourThree, zoom: 200),
    );
    title = 'tt2';
    expect(picture.title, const TitlePicture());
    title = 'tt1';
    expect(picture.title.zoom, 200);
  });

  test('an earlier save landing does not undo a newer choice', () {
    picture
      ..setSize(PictureSize.fill)
      ..setSize(PictureSize.stretch);
    var saved = const PlaybackPreferences();
    for (final save in saves) {
      saved = save(saved);
      picture.sync(saved.picture);
      expect(picture.size, PictureSize.stretch);
    }
    expect(saved.picture.size, PictureSize.stretch);
  });

  test('takes up choices made elsewhere', () {
    picture.sync(const PictureSettings(size: PictureSize.fill));
    expect(picture.size, PictureSize.fill);
    expect(deinterlaced, 0);
    picture.sync(const PictureSettings(deinterlacing: Deinterlacing.off));
    expect(deinterlaced, 1);
    picture.setDeinterlacing(Deinterlacing.on);
    expect(deinterlaced, 2);
  });
}
