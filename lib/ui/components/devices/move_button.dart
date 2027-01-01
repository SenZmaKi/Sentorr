import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../sync/move/notifier.dart';
import 'device_button.dart';

/// Moves what plays, here or elsewhere, to the device chosen in the picker.
class MoveButton extends ConsumerWidget {
  const MoveButton({
    super.key,
    this.inPlayer = false,
    this.padding = EdgeInsets.zero,
  });

  final bool inPlayer;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final move = ref.watch(moveProvider.notifier);
    return DeviceButton(
      state: ref.watch(moveProvider),
      inPlayer: inPlayer,
      padding: padding,
      onChoose: move.choose,
      onOpened: move.opened,
      onClosed: move.closed,
    );
  }
}
