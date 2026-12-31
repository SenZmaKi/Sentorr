import 'package:flutter/material.dart';
import 'package:media_kit/media_kit.dart';

import '../../components/interactive.dart';
import 'menu_rows.dart';
import 'local_actions.dart';

class ScreenshotAction extends StatefulWidget {
  const ScreenshotAction({super.key, required this.actions});

  final LocalPlayerActions actions;

  @override
  State<ScreenshotAction> createState() => _ScreenshotActionState();
}

class _ScreenshotActionState extends State<ScreenshotAction> {
  bool _saving = false;

  Future<void> _capture() async {
    setState(() => _saving = true);
    try {
      await widget.actions.takeScreenshot(context);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final engine = widget.actions.engine;
    final supported =
        engine.player.platform is! NativePlayer || engine.supportsFrameCapture;
    return PlayerMenuRow(
      icon: Icons.photo_camera_outlined,
      label: shortcutLabel(context, 'Take screenshot (Shift S)'),
      value: !supported
          ? 'Unavailable'
          : _saving
          ? 'Saving…'
          : null,
      onTap: _saving || !supported ? null : _capture,
    );
  }
}
