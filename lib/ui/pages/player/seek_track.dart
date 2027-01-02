import 'package:flutter/material.dart';

import '../../../player/preview/frame.dart';
import '../../shared/theme/theme.dart';

/// A named stretch of the timeline, as fractions of its length.
typedef SeekChapter = ({double start, double end, String label});

/// The chapter covering [fraction], if any.
SeekChapter? chapterAt(List<SeekChapter> chapters, double fraction) =>
    chapters.where((c) => fraction >= c.start && fraction < c.end).firstOrNull;

/// Paints the seek track's spans and its thumb, which grows with [active].
/// Chapter boundaries cut small gaps in the track.
class SeekTrackPainter extends CustomPainter {
  SeekTrackPainter({
    required this.played,
    required this.downloaded,
    required this.hover,
    required this.active,
    required this.focused,
    this.focusWidth = Borders.focus,
    required this.colors,
    this.flat = false,
    this.chapters = const [],
  });

  final List<SeekChapter> chapters;

  final PlayerColors colors;

  /// Fills the whole height without rounding, e.g. along a card's edge.
  final bool flat;

  final double played, active;
  final List<({double start, double end})> downloaded;
  final double? hover;
  final bool focused;

  /// Width of the ring around the thumb while [focused].
  final double focusWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final h = flat
        ? size.height
        : PlayerMetrics.track +
              (PlayerMetrics.trackActive - PlayerMetrics.track) * active;
    final y = size.height / 2;
    final w = size.width;
    void span(double from, double to, Color color) {
      if (to <= from) return;
      canvas.drawRRect(
        RRect.fromLTRBR(
          w * from,
          y - h / 2,
          w * to,
          y + h / 2,
          Radius.circular(flat ? 0 : h / 2),
        ),
        Paint()..color = color,
      );
    }

    final cuts = {
      for (final c in chapters) ...[c.start, c.end],
    }.where((f) => f > 0 && f < 1);
    if (cuts.isNotEmpty) canvas.saveLayer(Offset.zero & size, Paint());
    span(0, 1, colors.trackUnloaded);
    for (final range in downloaded) {
      span(
        range.start.clamp(0, 1),
        range.end.clamp(0, 1),
        colors.inactiveTrack,
      );
    }
    final hovered = hover;
    if (hovered != null && hovered > played) {
      span(played, hovered, colors.trackHover);
    }
    span(0, played.clamp(0, 1), colors.foreground);
    if (cuts.isNotEmpty) {
      final clear = Paint()..blendMode = BlendMode.clear;
      for (final f in cuts) {
        canvas.drawRect(
          Rect.fromCenter(
            center: Offset(w * f, y),
            width: _gap,
            height: size.height,
          ),
          clear,
        );
      }
      canvas.restore();
    }

    final r = PlayerMetrics.thumb / 2 * active;
    if (r <= 0) return;
    final center = Offset(w * played.clamp(0, 1), y);
    canvas.drawCircle(
      center.translate(0, 1),
      r + 1,
      Paint()
        ..color = const Color(0x52000000)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2),
    );
    canvas.drawCircle(center, r, Paint()..color = colors.foreground);
    if (focused) {
      canvas.drawCircle(
        center,
        r + Borders.focus + focusWidth,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = focusWidth
          ..color = colors.focus,
      );
    }
  }

  @override
  bool shouldRepaint(SeekTrackPainter old) =>
      old.played != played ||
      old.downloaded != downloaded ||
      old.hover != hover ||
      old.active != active ||
      old.focused != focused ||
      old.flat != flat ||
      old.chapters != chapters ||
      old.colors != colors;

  static const _gap = 2.0;
}

/// The time under the pointer, floating above the track, kept inside it.
class SeekTimeBubble extends StatelessWidget {
  const SeekTimeBubble({
    required this.label,
    this.image,
    this.stale = false,
    required this.x,
    required this.width,
    this.lift = 0,
  });

  final PreviewFrame? image;

  /// [image] is of an earlier target, still up while this one's loads.
  final bool stale;
  final String label;
  final double x, width, lift;

  @override
  Widget build(BuildContext context) {
    final bubbleWidth =
        (image == null && !label.contains(' · ')
                ? 88.0
                : PlayerMetrics.previewWidth)
            .clamp(0.0, width);
    final left = (x - bubbleWidth / 2).clamp(0.0, width - bubbleWidth);
    final colors = context.player;
    final radius = BorderRadius.circular(Radii.control);
    return Positioned(
      left: left,
      bottom: Space.s24 + Space.s4 + lift,
      width: bubbleWidth,
      child: IgnorePointer(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (image != null) ...[
              DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: radius,
                  boxShadow: context.depth.of(SurfaceDepth.floating).shadows,
                ),
                child: Container(
                  clipBehavior: Clip.antiAlias,
                  foregroundDecoration: BoxDecoration(
                    borderRadius: radius,
                    border: Border.all(
                      color: colors.previewBorder,
                      width: Borders.edge,
                    ),
                  ),
                  decoration: BoxDecoration(
                    color: colors.previewBackdrop,
                    borderRadius: radius,
                  ),
                  child: AspectRatio(
                    aspectRatio: PlayerMetrics.previewAspectRatio,
                    child: Opacity(
                      opacity: stale ? 0.35 : 1,
                      child: Image(
                        image: PreviewImage(image!),
                        fit: BoxFit.cover,
                        gaplessPlayback: true,
                        excludeFromSemantics: true,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: Space.s8),
            ],
            DecoratedBox(
              decoration: BoxDecoration(
                color: colors.controlSurface,
                borderRadius: BorderRadius.circular(Radii.full),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: Space.s12,
                  vertical: Space.s4,
                ),
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.type.timecode.copyWith(
                    color: colors.foreground,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
