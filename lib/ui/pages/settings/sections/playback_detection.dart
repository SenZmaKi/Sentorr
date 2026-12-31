import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../player/compatibility_probe.dart';
import '../../../../settings/notifier.dart';
import '../../../../shared/errors/error_reports.dart';
import '../../../components/adaptive_sheet.dart';
import 'playback_detection_dialog.dart';

/// Runs the compatibility test and saves what the viewer confirms. False when
/// it was cancelled or found nothing, leaving the settings as they were.
Future<bool> detectVideoCompatibility(
  BuildContext context,
  WidgetRef ref, [
  CompatibilityProbeFactory probeFactory = CompatibilityProbe.new,
]) async {
  final notifier = ref.read(settingsProvider.notifier);
  final detected = await showAdaptiveSheet<DetectedFormats>(
    context,
    maxWidth: 640,
    dismissible: false,
    builder: (_) => PlaybackDetectionDialog(probeFactory: probeFactory),
  );
  if (detected == null) return false;
  try {
    await notifier.update(
      (settings) => settings.copyWith(
        streaming: withDetectedFormats(
          settings.streaming,
          detected,
        ).copyWith(videoTestOffered: true),
      ),
    );
  } catch (error, stack) {
    ErrorReports.report('Could not save video configuration', error, stack);
  }
  return true;
}
