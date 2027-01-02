import 'dart:math';

import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';

import '../../../player/stream/subtitles.dart';
import '../../../settings/subtitle_style.dart';
import '../../components/motion.dart';
import '../../shared/layout/adaptive.dart';
import '../../shared/theme/theme.dart';
import 'caption_text.dart';
import 'player_value.dart';

/// Subtitles drawn by the app rather than the video surface, so they use
/// caption styling that stays legible over any picture and rise above the
/// controls instead of hiding behind them.
class CaptionsView extends StatelessWidget {
  const CaptionsView({
    super.key,
    required this.player,
    required this.captions,
    required this.lifted,
    required this.clearance,
    this.compact = false,
    this.style = const SubtitleStyle(),
  });

  final Player player;
  final PlaybackSubtitles captions;

  /// Controls are showing; captions clear the bottom bar.
  final bool lifted;

  /// How much of the bottom those take.
  final double clearance;

  /// Mini and pop-out players have no bottom control bar to clear.
  final bool compact;
  final SubtitleStyle style;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: captions,
      builder: (context, _) =>
          captions.visible ? _overlay(context) : const SizedBox.shrink(),
    );
  }

  /// Scales with the picture, within readable bounds. A small picture keeps
  /// its own whatever the viewer's size, so captions never fill it.
  double _size(double height) {
    final scale = style.scale / 100;
    return compact
        ? (height * 0.042 * scale).clamp(12.0, 24.0)
        : (height * 0.042).clamp(16.0, 44.0) * scale;
  }

  double _bottom(BuildContext context, double height) {
    final raised = height * style.raised / 100;
    if (compact) return (height * 0.05).clamp(4.0, 16.0) + raised;
    // Near the frame's bottom edge, as YouTube and broadcast captions sit,
    // without crowding it on short phone screens.
    final resting = (height * 0.08).clamp(Space.s16, Space.s48) + raised;
    // Captions already above the controls stay where they are.
    return lifted ? max(clearance, resting) : resting;
  }

  Widget _overlay(BuildContext context) => IgnorePointer(
    child: LayoutBuilder(
      builder: (context, box) {
        final size = _size(box.maxHeight);
        final overscan = context.overscan;
        return Padding(
          padding: EdgeInsets.symmetric(
            horizontal: compact
                ? Space.s8
                // Larger lines reach the edges a television may cut off.
                : style.scale > 100
                ? max(Space.s24, overscan.left)
                : Space.s24,
          ),
          child: TweenAnimationBuilder(
            tween: Tween<double>(end: _bottom(context, box.maxHeight)),
            duration: reduceMotion(context) ? Duration.zero : Motion.panel,
            curve: Motion.change,
            builder: (context, bottom, child) => CustomSingleChildLayout(
              delegate: _AboveBottom(
                bottom,
                top: max(compact ? 0 : Space.s8, overscan.top),
              ),
              child: child,
            ),
            child: PlayerValue(
              stream: player.stream.subtitle,
              initial: player.state.subtitle,
              builder: (context, lines) {
                final text = lines
                    .where((l) => l.trim().isNotEmpty)
                    .join('\n')
                    .trim();
                if (text.isEmpty) return const SizedBox.shrink();
                return Semantics(
                  liveRegion: true,
                  child: CaptionText(
                    text,
                    size: size,
                    background: style.background,
                  ),
                );
              },
            ),
          ),
        );
      },
    ),
  );
}

/// Centres its child [bottom] above the lower edge, or lower when it is too
/// tall to fit beneath [top] from there.
class _AboveBottom extends SingleChildLayoutDelegate {
  const _AboveBottom(this.bottom, {required this.top});

  final double bottom, top;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      constraints.loosen().copyWith(
        maxHeight: max(0, constraints.maxHeight - top),
      );

  @override
  Offset getPositionForChild(Size size, Size child) => Offset(
    (size.width - child.width) / 2,
    max(top, size.height - bottom - child.height),
  );

  @override
  bool shouldRelayout(_AboveBottom old) =>
      old.bottom != bottom || old.top != top;
}
