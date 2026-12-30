import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../player/engine.dart';
import '../../../player/sleep_timer.dart';
import '../../../settings/notifier.dart';
import '../../../skip/provider.dart';
import '../../components/interactive.dart';
import '../../shared/theme/theme.dart';
import 'player_ending.dart';
import 'player_ui.dart';
import 'player_value.dart';

/// Stands in for the Up next card where it has no room, on phones and the
/// docked player: over the last seconds, the one thing the viewer cannot
/// otherwise do in time is stay on this item.
class CancelNext extends ConsumerWidget {
  const CancelNext({super.key, required this.engine, this.small = false});

  final PlaybackEngine engine;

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
    final detection = ref.watch(skipDetectionProvider);
    final p = engine.player;
    return ValueListenableBuilder(
      valueListenable: detection.segments,
      builder: (context, segments, _) => PlayerValue(
        stream: p.stream.duration,
        initial: p.state.duration,
        builder: (context, total) => PlayerValue(
          stream: p.stream.position,
          initial: p.state.position,
          builder: (context, position) {
            final left = total - position;
            // As the card does, it waits for a scene after the credits.
            final resumes =
                detection.ready &&
                segments.resumesAfterCredits(position, total) != null;
            return !resumes &&
                    total > _lead &&
                    left > Duration.zero &&
                    left <= _lead
                ? CancelNextPill(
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

class CancelNextPill extends StatelessWidget {
  const CancelNextPill({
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
    final colors = context.player;
    return Interactive(
      onTap: onCancel,
      semanticLabel: 'Next in $seconds seconds. Cancel',
      borderRadius: Radii.full,
      focusColor: colors.focus,
      builder: (context, s) => Container(
        constraints: BoxConstraints(
          minHeight: small ? Space.s24 : context.density.control,
        ),
        padding: EdgeInsets.symmetric(horizontal: small ? Space.s8 : Space.s16),
        decoration: BoxDecoration(
          color: colors.controlSurface,
          borderRadius: BorderRadius.circular(Radii.full),
        ),
        // Large text must not outgrow the docked card.
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: Space.s4,
            children: [
              Text(
                'Next in ${seconds}s',
                style: (small ? context.type.caption : context.type.label)
                    .copyWith(
                      color: colors.foregroundSecondary,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
              ),
              Text(
                'Cancel',
                style: (small ? context.type.caption : context.type.label)
                    .copyWith(
                      color: colors.foreground,
                      fontWeight: FontWeight.w600,
                    ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
