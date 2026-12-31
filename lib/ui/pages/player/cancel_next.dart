import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../player/playback_controls.dart';
import '../../../player/sleep_timer.dart';
import '../../../settings/notifier.dart';
import '../../components/buttons.dart';
import '../../components/interactive.dart';
import '../../components/surface.dart';
import '../../shared/theme/theme.dart';
import 'player_ending.dart';
import 'player_ui.dart';
import 'skip_segments.dart';

/// Stands in for the Up next card where it has no room, on phones and the
/// docked player: over the last seconds, the one thing the viewer cannot
/// otherwise do in time is stay on this item.
class CancelNext extends ConsumerWidget {
  const CancelNext({super.key, required this.controls, this.small = false});

  final PlaybackControls controls;

  /// For the docked card, whose controls shrink too.
  final bool small;

  static const _lead = Duration(seconds: 12);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ui = PlayerUiScope.of(context);
    final advances = advancesOnItsOwn(
      autoPlayNext: ref.watch(
        settingsProvider.select((s) => s.skip.autoPlayNext),
      ),
      dismissed: ui.upNextDismissed,
      sleep: ref.watch(sleepTimerProvider),
    );
    if (!advances) return const SizedBox.shrink();
    return ValueListenableBuilder(
      valueListenable: controls.duration,
      builder: (context, total, _) => ValueListenableBuilder(
        valueListenable: controls.position,
        builder: (context, position, _) => SkipSegments(
          controls: controls,
          builder: (context, segments, ready) {
            final left = total - position;
            // As the card does, it waits for a scene after the credits.
            final resumes =
                ready && segments.resumesAfterCredits(position, total) != null;
            return !resumes &&
                    total > _lead &&
                    left > Duration.zero &&
                    left <= _lead
                ? CancelNextButton(
                    seconds: (left.inMilliseconds / 1000).ceil(),
                    small: small,
                    onCancel: ui.dismissUpNext,
                  )
                : const SizedBox.shrink();
          },
        ),
      ),
    );
  }
}

/// One target, drawn as the app's secondary button; the docked card gets the
/// same surface at a size it has room for.
class CancelNextButton extends StatelessWidget {
  const CancelNextButton({
    super.key,
    required this.seconds,
    required this.onCancel,
    this.small = false,
  });

  final int seconds;
  final bool small;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final style = small ? context.type.caption : context.type.label;
    final spoken = 'Next in $seconds seconds. Cancel';
    // Large text must not outgrow the docked card.
    final content = FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: Space.s8,
        children: [
          Text(
            'Next in ${seconds}s',
            style: style.copyWith(
              color: c.foregroundMuted,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          Text(
            'Cancel',
            style: style.copyWith(
              color: c.foreground,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
    if (!small) {
      return SButton(label: spoken, labelContent: content, onPressed: onCancel);
    }
    final raised = context.depth.of(SurfaceDepth.raised);
    return Interactive(
      onTap: onCancel,
      semanticLabel: spoken,
      borderRadius: Radii.chip,
      builder: (context, s) => DepthBox(
        style: s.pressed
            ? raised.pressed(c.statePressed)
            : s.hovered
            ? raised.hovered()
            : raised,
        radius: Radii.chip,
        border: Border.all(color: c.borderStrong),
        minHeight: Space.s24,
        padding: const EdgeInsets.symmetric(horizontal: Space.s8),
        child: content,
      ),
    );
  }
}
