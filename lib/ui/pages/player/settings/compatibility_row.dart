import 'package:flutter/material.dart';

import '../../../../settings/video_compatibility.dart';
import '../menu_rows.dart';
import '../local_actions.dart';

/// Opens video compatibility, showing what the open video is using.
class CompatibilityRow extends StatefulWidget {
  const CompatibilityRow({
    super.key,
    required this.actions,
    required this.initial,
    required this.onTap,
  });

  final LocalPlayerActions actions;
  final bool initial;
  final VoidCallback onTap;

  @override
  State<CompatibilityRow> createState() => _CompatibilityRowState();
}

class _CompatibilityRowState extends State<CompatibilityRow> {
  /// What the open video is really decoded with.
  VideoDecoderMode? _active;

  @override
  void initState() {
    super.initState();
    _readActive();
  }

  Future<void> _readActive() async {
    final active = await widget.actions.engine.activeVideoDecoder();
    if (mounted) setState(() => _active = active);
  }

  @override
  Widget build(BuildContext context) {
    final current = widget.actions.engine.currentVideoCompatibility;
    final decoder = autoLabel(
      current.decoder.label,
      current.decoder == VideoDecoderMode.auto,
      _active?.label,
    );
    return PlayerMenuRow(
      icon: Icons.memory_outlined,
      label: 'Video compatibility',
      value: current.renderer == VideoRendererMode.auto
          ? decoder
          : '$decoder · ${current.renderer.label}',
      scrollValue: true,
      chevron: true,
      initial: widget.initial,
      onTap: widget.onTap,
    );
  }
}
