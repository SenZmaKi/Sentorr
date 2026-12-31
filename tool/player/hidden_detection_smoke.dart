import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sentorr/player/compatibility_probe.dart';
import 'package:sentorr/ui/pages/settings/sections/playback_detection_dialog.dart';
import 'package:sentorr/ui/shared/theme/theme.dart';

/// Hides the app for longer than the renderer timeout as a test starts its
/// player, then in the middle of one, and expects detection to finish anyway.
/// A hidden app draws no frames, which MediaKit's renderer waits for.
Future<void> verifyHiddenDetection(ProviderContainer container) async {
  runApp(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: buildSentorrTheme(Brightness.dark),
        home: Scaffold(
          body: PlaybackDetectionDialog(probeFactory: CompatibilityProbe.new),
        ),
      ),
    ),
  );
  final binding = WidgetsBinding.instance;
  void show(bool visible) {
    for (final state in [
      AppLifecycleState.inactive,
      visible ? AppLifecycleState.resumed : AppLifecycleState.hidden,
    ]) {
      // ignore: invalid_use_of_protected_member
      binding.handleAppLifecycleStateChanged(state);
    }
  }

  bool shows(String text) {
    var found = false;
    void visit(Element element) {
      if (element.widget case Text(:final data?) when data.contains(text)) {
        found = true;
      }
      element.visitChildren(visit);
    }

    binding.rootElement?.visitChildren(visit);
    return found;
  }

  show(true);
  await binding.endOfFrame;
  for (final wait in [Duration.zero, const Duration(seconds: 6)]) {
    await Future<void>.delayed(wait);
    show(false);
    print('HIDDEN_SMOKE hidden');
    await Future<void>.delayed(const Duration(seconds: 12));
    show(true);
    print('HIDDEN_SMOKE shown');
  }
  final watch = Stopwatch()..start();
  while (!shows('Looks good')) {
    if (shows('timed out') || shows('No compatible')) {
      throw StateError('Hiding the app failed the compatibility test');
    }
    if (watch.elapsed > const Duration(minutes: 3)) {
      throw StateError('Detection did not finish after the app came back');
    }
    await Future<void>.delayed(const Duration(milliseconds: 200));
  }
  print('HIDDEN_READY');
}
