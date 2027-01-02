import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../../settings/notifier.dart';
import '../../../settings/streaming_settings.dart';
import '../../shared/layout/adaptive.dart';
import 'menu_rows.dart';
import 'local_actions.dart';

final _log = Logger('sentorr.player.compatibility');

/// Applies a choice to the existing player before remembering it on this device.
class VideoCompatibilityMenu extends ConsumerStatefulWidget {
  const VideoCompatibilityMenu({super.key, required this.actions});

  final LocalPlayerActions actions;

  @override
  ConsumerState<VideoCompatibilityMenu> createState() =>
      _VideoCompatibilityMenuState();
}

class _VideoCompatibilityMenuState
    extends ConsumerState<VideoCompatibilityMenu> {
  bool _applying = false;
  String? _message;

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

  Future<void> _apply(VideoCompatibility next) async {
    final engine = widget.actions.engine;
    if (_applying) return;
    final settings = ref.read(settingsProvider.notifier);
    final format = engine.videoFormat;
    final savedBefore = ref
        .read(settingsProvider)
        .streaming
        .videoCompatibilityFor(format);
    setState(() {
      _applying = true;
      _message = 'Switching video configuration…';
    });
    try {
      await engine.updateVideoCompatibility(next);
      if (savedBefore == next) {
        if (mounted) setState(() => _message = 'Configuration applied');
        return;
      }
      var latestSaved = savedBefore;
      try {
        await settings.update((s) {
          latestSaved = s.streaming.videoCompatibilityFor(format);
          // A later settings edit takes precedence over this one.
          if (latestSaved != savedBefore) return s;
          return s.copyWith(
            streaming: s.streaming.withVideoCompatibility(format, next),
          );
        });
      } catch (_) {
        await engine.updateVideoCompatibility(latestSaved);
        rethrow;
      }
      if (latestSaved != savedBefore) {
        await engine.updateVideoCompatibility(latestSaved);
        if (mounted) setState(() => _message = 'Using updated settings');
        return;
      }
      if (mounted) {
        setState(
          () => _message = format == null
              ? 'Configuration saved'
              : 'Saved for ${format.label} videos',
        );
      }
    } catch (error, stack) {
      _log.warning('Could not apply ${next.label}', error, stack);
      if (mounted) {
        setState(
          () => _message = engine.videoCompatibilityNeedsRecovery
              ? 'Could not restore video output. Select a configuration to retry.'
              : 'Could not switch video configuration',
        );
      }
    } finally {
      if (mounted) {
        setState(() => _applying = false);
        await _readActive();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final engine = widget.actions.engine;
    final format = engine.videoFormat;
    final chosen = ref
        .watch(
          settingsProvider.select(
            (s) => s.streaming.videoCompatibilityFor(format),
          ),
        )
        .normalized();
    final fallback = engine.usingVideoFallback;
    // GPU taken for one video's subtitles is not saved, but is in use.
    final inUse = engine.currentVideoCompatibility;
    final unsaved =
        chosen.resolve().isDirect && !inUse.resolve().isDirect && !_applying;
    final current = fallback || unsaved ? inUse : chosen;
    final renderers = VideoCompatibility.renderers();
    // A remote's focus would be lost from a row going dead under it.
    final locked = _applying && context.input != InputMode.remote;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (fallback)
          PlayerMenuNote(
            'Direct surface cannot play this video, so it is using GPU.',
          )
        else if (format != null)
          PlayerMenuNote(
            'Changes apply to ${format.label} videos on this device.',
          ),
        PlayerMenuHeading('Decoder'),
        for (final decoder in VideoCompatibility.decoders())
          PlayerMenuRow(
            label: autoLabel(
              decoder.label,
              decoder == VideoDecoderMode.auto &&
                  current.decoder == VideoDecoderMode.auto,
              _active?.label,
            ),
            selected: current.decoder == decoder,
            onTap: locked
                ? null
                : () => _apply(current.copyWith(decoder: decoder)),
          ),
        if (renderers.length > 1) ...[
          PlayerMenuHeading('Renderer'),
          for (final renderer in renderers)
            PlayerMenuRow(
              label: autoLabel(
                renderer.label,
                renderer == VideoRendererMode.auto,
                current
                    .copyWith(renderer: VideoRendererMode.auto)
                    .resolve()
                    .renderer
                    .label,
              ),
              selected: current.renderer == renderer,
              // The decoder, above, is where a remote starts.
              initial: false,
              onTap: locked
                  ? null
                  : () => _apply(current.copyWith(renderer: renderer)),
            ),
        ],
        if (current.resolve().isDirect)
          PlayerMenuNote(
            'Direct surface disables video screenshots and frame-based credits detection.',
          ),
        if (_message case final message?) PlayerMenuNote(message),
      ],
    );
  }
}
