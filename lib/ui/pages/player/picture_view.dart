import 'package:flutter/material.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../../../player/picture.dart';
import '../../../settings/picture_settings.dart';

/// The video, sized as [picture] says. Docked and popped-out players are too
/// small to crop: [plain] always fits, though in the shape chosen for it.
class PictureView extends StatelessWidget {
  const PictureView({
    super.key,
    required this.controller,
    required this.picture,
    this.plain = false,
  });

  final VideoController controller;
  final PlaybackPicture picture;
  final bool plain;

  /// Stands in for the video where there is no decoder to draw one.
  @visibleForTesting
  static Widget? still;

  @override
  Widget build(BuildContext context) {
    if (still case final still?) return still;
    // Fills whatever [PictureFrame] gives it. MediaKit's own aspect ratio
    // cannot be cleared again once set, and it has no zoom.
    final video = Video(
      controller: controller,
      fit: BoxFit.fill,
      controls: NoVideoControls,
      // Sentorr owns focus pausing, including inactive and pop-out behavior.
      pauseUponEnteringBackgroundMode: false,
      resumeUponEnteringForegroundMode: false,
      fill: Colors.black,
      subtitleViewConfiguration: const SubtitleViewConfiguration(
        visible: false,
      ),
    );
    return ValueListenableBuilder<PlatformVideoController?>(
      valueListenable: controller.notifier,
      child: video,
      builder: (context, platform, video) => ListenableBuilder(
        listenable: Listenable.merge([picture, platform?.rect]),
        builder: (context, _) => PictureFrame(
          video: platform?.rect.value?.size,
          size: plain ? PictureSize.fit : picture.size,
          aspect: picture.title.aspect.ratio,
          zoom: plain ? 1 : picture.title.zoom / 100,
          child: video!,
        ),
      ),
    );
  }
}

/// Gives [child] the size the picture has in the room there is, centred, and
/// clips what reaches past it.
class PictureFrame extends StatelessWidget {
  const PictureFrame({
    super.key,
    required this.video,
    this.size = PictureSize.fit,
    this.aspect,
    this.zoom = 1,
    required this.child,
  });

  /// The video's own size; null until it is known.
  final Size? video;
  final PictureSize size;

  /// Shown instead of the video's own, when not null.
  final double? aspect;
  final double zoom;
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final shown = _sizeIn(box.biggest);
      return ClipRect(
        child: OverflowBox(
          minWidth: shown.width,
          maxWidth: shown.width,
          minHeight: shown.height,
          maxHeight: shown.height,
          child: child,
        ),
      );
    },
  );

  Size _sizeIn(Size room) {
    final video = this.video;
    if (video == null || video.isEmpty || room.isEmpty) return room;
    final ratio = aspect ?? video.aspectRatio;
    final wider = ratio > room.aspectRatio;
    final fitted = switch (size) {
      PictureSize.stretch => room,
      PictureSize.fit when wider => Size(room.width, room.width / ratio),
      PictureSize.fill when !wider => Size(room.width, room.width / ratio),
      _ => Size(room.height * ratio, room.height),
    };
    return fitted * zoom;
  }
}
