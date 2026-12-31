import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../sync/places.dart';
import '../../../sync/session/device_info.dart';
import '../../shared/theme/theme.dart';
import '../artwork_frame.dart';
import '../buttons.dart';
import '../device_icon.dart';
import '../player_control.dart';
import 'device_picker.dart';

/// Opens the device picker, showing where playback is. Nothing at all with
/// no paired devices, [padding] included.
class DeviceButton extends ConsumerStatefulWidget {
  const DeviceButton({
    super.key,
    this.state = const PlaceState(),
    required this.onChoose,
    this.onOpened,
    this.onClosed,
    this.inPlayer = false,
    this.padding = EdgeInsets.zero,
  });

  final PlaceState state;

  /// These are as [showDevicePicker] has them, and still called when the
  /// button is gone by then.
  final ValueChanged<PlaybackPlace> onChoose;
  final VoidCallback? onOpened;
  final ValueChanged<PlaybackPlace?>? onClosed;

  /// Drawn as the player's top bar draws its buttons.
  final bool inPlayer;
  final EdgeInsetsGeometry padding;

  @override
  ConsumerState<DeviceButton> createState() => _DeviceButtonState();
}

class _DeviceButtonState extends ConsumerState<DeviceButton> {
  /// The latest state, for an open picker to follow.
  late final _state = ValueNotifier(widget.state);

  @override
  void didUpdateWidget(DeviceButton old) {
    super.didUpdateWidget(old);
    // Not during build: the picker listening is another route.
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (mounted) _state.value = widget.state;
    });
  }

  @override
  void dispose() {
    _state.dispose();
    super.dispose();
  }

  void _open() => showDevicePicker(
    context,
    state: _state,
    onChoose: widget.onChoose,
    onOpened: widget.onOpened,
    onClosed: widget.onClosed,
  );

  @override
  Widget build(BuildContext context) {
    final PlaceState(:preparing, :failure) = widget.state;
    // Not all of the places: what they play changes often.
    final (paired, kind, away, target, failed) = ref.watch(
      playbackPlacesProvider.select((places) {
        PlaybackPlace? byId(String? id) =>
            places.where((p) => p.id == id).firstOrNull;
        final current = places.where(widget.state.isCurrent).firstOrNull;
        return (
          places.length > 1,
          current?.kind,
          (current?.isHere ?? false) ? null : current?.name ?? 'another device',
          byId(preparing)?.name,
          byId(failure?.placeId)?.name,
        );
      }),
    );
    if (!paired) return const SizedBox.shrink();
    final label = target != null
        ? 'Getting $target ready'
        : failed != null
        ? "Couldn't play on $failed. ${failure!.reason}"
        : away != null
        ? 'Plays on $away'
        : 'Play on another device';
    return Padding(
      padding: widget.padding,
      child: Semantics(
        liveRegion: target != null || failed != null,
        child: Stack(
          alignment: Alignment.center,
          children: [
            _button(context, kind, label),
            if (target != null || failed != null)
              Positioned.fill(
                child: _Badge(
                  failed: target == null,
                  overPicture: widget.inPlayer && !context.player.floatingBars,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _button(BuildContext context, DeviceKind? kind, String label) {
    final icon = deviceIcon(kind);
    if (!widget.inPlayer) {
      return SIconButton(icon: icon, tooltip: label, onPressed: _open);
    }
    return context.player.floatingBars
        ? PlayerControl(icon: icon, tooltip: label, onPressed: _open)
        : OverlayIconButton(icon: icon, tooltip: label, onPressed: _open);
  }
}

/// On the icon's corner: a dot while a place prepares, an exclamation mark
/// when it could not take over. The button's label says both.
class _Badge extends StatelessWidget {
  const _Badge({required this.failed, required this.overPicture});

  final bool failed, overPicture;

  static const _size = 14.0;

  @override
  Widget build(BuildContext context) {
    final (ink, backing) = overPicture
        ? (OverlayColors.foreground, OverlayColors.onForeground)
        : (context.colors.foreground, context.colors.surface);
    return IgnorePointer(
      child: Center(
        child: Transform.translate(
          offset: const Offset(Space.s8, Space.s8),
          child: DecoratedBox(
            decoration: BoxDecoration(color: backing, shape: BoxShape.circle),
            child: SizedBox.square(
              dimension: _size,
              child: Icon(
                failed ? Icons.error_rounded : Icons.circle,
                size: failed ? _size : _size / 2,
                color: ink,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
