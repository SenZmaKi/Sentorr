import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/material.dart';

import '../../../player/linked/linked_controls.dart';
import '../../../player/linked/linked_playback.dart';
import '../../../player/models.dart';
import '../../components/buttons.dart';
import '../../components/device_icon.dart';
import '../../components/title_artwork.dart';
import '../../shared/layout/adaptive.dart';
import '../../shared/theme/theme.dart';
import 'elsewhere_volume.dart';
import 'player_actions.dart';
import 'player_layout.dart';

/// Where the picture would be, for playback on another device: the item's
/// artwork, the device it plays on and the way to stop it there. Docked, only
/// the artwork, which [ElsewhereLabel] names the device on.
class ElsewhereStage extends StatelessWidget {
  const ElsewhereStage({
    super.key,
    required this.actions,
    required this.item,
    required this.full,
  });

  final PlayerActions actions;
  final PlaybackItem? item;
  final bool full;

  @override
  Widget build(BuildContext context) {
    final item = this.item;
    if (item == null) return const SizedBox.expand();
    if (!full) return _still(item);
    return Stack(
      fit: StackFit.expand,
      children: [
        // The clock above ticks; this need not be blurred again for it.
        RepaintBoundary(
          child: Stack(
            fit: StackFit.expand,
            children: [
              ImageFiltered(
                imageFilter: ImageFilter.blur(
                  sigmaX: 24,
                  sigmaY: 24,
                  tileMode: TileMode.clamp,
                ),
                child: TitleBackdrop(title: item.series ?? item.title),
              ),
              ColoredBox(color: context.player.scrim),
            ],
          ),
        ),
        SafeArea(
          child: Padding(
            padding: _clearOfBars(context),
            child: LayoutBuilder(
              builder: (context, box) => _content(context, item, box.biggest),
            ),
          ),
        ),
      ],
    );
  }

  static Widget _still(PlaybackItem item) => item.title.poster != null
      ? TitleArtwork(image: item.title.poster)
      : TitleBackdrop(title: item.series ?? item.title);

  /// The bars stay up, and grow with the viewer's text.
  static EdgeInsets _clearOfBars(BuildContext context) {
    final layout = context.playerLayout, floating = context.player.floatingBars;
    final text = MediaQuery.textScalerOf(context).scale(Space.s48);
    final edge = math.max(Space.s24, context.overscan.top);
    return EdgeInsets.fromLTRB(
      Space.s24,
      edge + text + (floating ? Space.s24 : 0),
      Space.s24,
      layout.barClearance(floatingBars: floating),
    );
  }

  Widget _content(BuildContext context, PlaybackItem item, Size room) {
    // A pointer has it in the bar, and a television under Settings. While the
    // player docks there is no width for it.
    final volume = context.input.isTouch && room.width >= ElsewhereVolume.least;
    final linked = actions.linked;
    final words = linked == null
        ? const SizedBox.shrink()
        : _Device(linked: linked, actions: actions, volume: volume);
    // A phone on its side has no height for both.
    if (room.height < (volume ? _roomyVolume : _roomy)) {
      return Center(child: SingleChildScrollView(child: words));
    }
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Flexible(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: AspectRatio(
              aspectRatio: 16 / 9,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(Radii.card),
                child: _still(item),
              ),
            ),
          ),
        ),
        const SizedBox(height: Space.s24),
        words,
      ],
    );
  }

  static const _roomy = 280.0;
  static const _roomyVolume = _roomy + PlayerMetrics.control + Space.s16;
}

class _Device extends StatelessWidget {
  const _Device({
    required this.linked,
    required this.actions,
    required this.volume,
  });

  final LinkedPlaybackControls linked;
  final PlayerActions actions;
  final bool volume;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: linked.device,
    builder: (context, device, _) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          liveRegion: true,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                deviceIcon(device.kind),
                size: IconSizes.control,
                color: context.player.foregroundSecondary,
              ),
              const SizedBox(width: Space.s8),
              Flexible(
                child: Text(
                  device.inReach
                      ? 'On ${device.name}'
                      : '${device.name} is out of reach',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: context.type.body.copyWith(
                    color: context.player.foreground,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: Space.s16),
        if (volume) ...[
          ElsewhereVolume(actions: actions, enabled: device.inReach),
          const SizedBox(height: Space.s16),
        ],
        StopElsewhere(actions: actions),
      ],
    ),
  );
}

/// Ends playback on the other device; nothing for playback here.
class StopElsewhere extends StatelessWidget {
  const StopElsewhere({super.key, required this.actions});

  final PlayerActions actions;

  @override
  Widget build(BuildContext context) {
    final linked = actions.linked;
    if (linked == null) return const SizedBox.shrink();
    return ValueListenableBuilder(
      valueListenable: linked.device,
      builder: (context, device, _) => SButton(
        label: 'Stop on ${device.name}',
        icon: Icons.stop_rounded,
        onPressed: device.inReach ? actions.close : null,
      ),
    );
  }
}

/// Which device the docked player is for.
class ElsewhereLabel extends StatelessWidget {
  const ElsewhereLabel(this.device, {super.key});

  final LinkedDevice device;

  @override
  Widget build(BuildContext context) => Semantics(
    label: device.inReach
        ? 'On ${device.name}'
        : '${device.name} is out of reach',
    excludeSemantics: true,
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: context.player.controlSurface,
        borderRadius: BorderRadius.circular(Radii.chip),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: Space.s8,
          vertical: Space.s4,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              deviceIcon(device.kind),
              size: IconSizes.metadata,
              color: context.player.foreground,
            ),
            const SizedBox(width: Space.s4),
            Flexible(
              child: Text(
                device.inReach ? device.name : 'Out of reach',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.type.caption.copyWith(
                  color: context.player.foreground,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
