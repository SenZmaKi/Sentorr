import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../player/compatibility_probe.dart';
import '../../player/launch.dart';
import '../../settings/notifier.dart';
import '../pages/settings/sections/playback_detection.dart';
import '../shared/theme/theme.dart';
import 'adaptive_sheet.dart';
import 'buttons.dart';
import 'dialog_actions.dart';
import 'remote/remote.dart';

final _log = Logger('sentorr.video_test_offer');

/// Offers the video compatibility test once, before the first thing the
/// viewer plays. Playback goes ahead whatever they answer.
class VideoTestOffer extends ConsumerStatefulWidget {
  const VideoTestOffer({
    super.key,
    required this.child,
    this.probeFactory = CompatibilityProbe.new,
  });

  final Widget child;
  final CompatibilityProbeFactory probeFactory;

  @override
  ConsumerState<VideoTestOffer> createState() => _VideoTestOfferState();
}

class _VideoTestOfferState extends ConsumerState<VideoTestOffer> {
  late final PlaybackLaunchNotifier _launch;

  @override
  void initState() {
    super.initState();
    // Read here, as ref is unusable by the time of dispose.
    _launch = ref.read(playbackLaunchProvider.notifier);
    if (!ref.read(settingsProvider).streaming.videoTestOffered) {
      _launch.beforePlayback = _offer;
    }
  }

  @override
  void dispose() {
    if (_launch.beforePlayback == _offer) _launch.beforePlayback = null;
    super.dispose();
  }

  Future<void> _offer() async {
    _launch.beforePlayback = null;
    // They may have run it from settings since the app started.
    if (!mounted || ref.read(settingsProvider).streaming.videoTestOffered) {
      return;
    }
    // Remembered before asking, so a crash or restart never repeats it.
    try {
      await ref
          .read(settingsProvider.notifier)
          .update(
            (s) => s.copyWith(
              streaming: s.streaming.copyWith(videoTestOffered: true),
            ),
          );
    } catch (error, stack) {
      _log.warning('Could not remember the video test offer', error, stack);
    }
    if (!mounted) return;
    final accepted = await _show(
      title: 'Get the best picture on this device',
      message:
          'Sentorr can play short test videos to find what works best here. '
          'It usually takes under a minute and nothing leaves this device. Your '
          'video starts afterwards.',
      action: 'Run test',
      dismiss: 'Not now',
    );
    if (!mounted) return;
    _log.info('Video test ${accepted ? 'accepted' : 'declined'}');
    if (accepted &&
        await detectVideoCompatibility(context, ref, widget.probeFactory)) {
      return;
    }
    if (!mounted) return;
    await _show(
      title: 'You can test later',
      message:
          'Without the test you may run into playback issues, like stuttering '
          'or a distorted picture. Run it any time from Settings → Streaming '
          '→ Video compatibility.',
      action: 'Got it',
    );
  }

  Future<bool> _show({
    required String title,
    required String message,
    required String action,
    String? dismiss,
  }) async =>
      await showAdaptiveSheet<bool>(
        context,
        maxWidth: 440,
        builder: (context) => SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: context.type.title.copyWith(
                  color: context.colors.foreground,
                ),
              ),
              const SizedBox(height: Space.s8),
              Text(
                message,
                style: context.type.body.copyWith(
                  color: context.colors.foregroundSecondary,
                ),
              ),
              const SizedBox(height: Space.s24),
              DialogActions(
                children: [
                  if (dismiss != null)
                    SButton.ghost(
                      label: dismiss,
                      onPressed: () => Navigator.pop(context, false),
                    ),
                  InitialFocus(
                    child: SButton.primary(
                      label: action,
                      onPressed: () => Navigator.pop(context, true),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ) ??
      false;

  @override
  Widget build(BuildContext context) => widget.child;
}
