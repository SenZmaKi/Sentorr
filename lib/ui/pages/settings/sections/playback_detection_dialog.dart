import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../../../../player/compatibility_probe.dart';
import '../../../../player/compatibility_search.dart';
import '../../../../player/session.dart';
import '../../../../settings/notifier.dart';
import '../../../../settings/streaming_settings.dart';
import '../../../../shared/app_lifecycle.dart';
import '../../../components/buttons.dart';
import '../../../components/dialog_actions.dart';
import '../../../shared/layout/adaptive.dart';
import '../../../shared/theme/theme.dart';
import 'playback_detection_guide.dart';
import 'playback_detection_summary.dart';
import 'playback_detection_video.dart';

enum _Answer { good, wrong, again }

/// Tests how this device plays each format, has the viewer check the picture
/// and sums up what was picked. Pops with the picks, or null for none.
class PlaybackDetectionDialog extends ConsumerStatefulWidget {
  const PlaybackDetectionDialog({super.key, required this.probeFactory});

  final CompatibilityProbeFactory probeFactory;

  @override
  ConsumerState<PlaybackDetectionDialog> createState() =>
      _PlaybackDetectionDialogState();
}

class _PlaybackDetectionDialogState
    extends ConsumerState<PlaybackDetectionDialog> {
  // Each run has its own, as cancelling one is final.
  late CompatibilityProbe _probe;
  late CompatibilitySearch _search;
  VideoController? _video;
  Completer<_Answer>? _choice;
  VideoCompatibility? _configuration;
  CompatibilityClip? _clip;
  int _order = 0;
  List<CompatibilityClip> _clips = const [];
  List<CompatibilityClip>? _reviewing;
  bool _failed = false;
  bool _cancelled = false;

  /// Leave as soon as the run has stopped, whatever it found.
  bool _closing = false;

  /// What was confirmed, null until a run has confirmed something.
  Map<VideoFormat, CompatibilityResult>? _picked;
  Set<VideoFormat> _missed = const {};
  bool _summary = false;

  /// Holds the action buttons, to give a remote the main one at each step.
  final _actions = FocusNode(canRequestFocus: false, skipTraversal: true);

  @override
  void initState() {
    super.initState();
    _prepare(CompatibilityClip.values);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_run(CompatibilityClip.values));
    });
  }

  Future<void> _onVideo(VideoController? video) async {
    if (!mounted) return;
    setState(() => _video = video);
    // The controller schedules initialization in the next frame. Wait for
    // mounting/detaching the actual Video widget, before using/disposing it.
    await WidgetsBinding.instance.endOfFrame.timeout(
      const Duration(seconds: 1),
      onTimeout: () {},
    );
  }

  void _onClip(CompatibilityClip clip) {
    if (mounted) setState(() => _clip = clip);
  }

  static bool _onScreen(AppLifecycleState state) =>
      state == AppLifecycleState.resumed || state == AppLifecycleState.inactive;

  /// Tests [config], starting over whenever the app leaves the screen.
  Future<Map<CompatibilityClip, CompatibilityResult>?> _test(
    VideoCompatibility config,
    int order, {
    List<CompatibilityClip> clips = CompatibilityClip.values,
    Future<void> Function()? review,
  }) async {
    while (true) {
      // No frame comes while the app is hidden, however long that lasts.
      WidgetsBinding.instance.scheduleFrame();
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted || _cancelled) return null;
      final results = await _probe.test(
        config,
        order,
        clips: clips,
        review: review,
      );
      if (results != null || !_probe.interrupted) return results;
    }
  }

  Future<Map<CompatibilityClip, CompatibilityResult>?> _tryCandidate(
    VideoCompatibility config,
    int order,
    List<CompatibilityClip> clips,
  ) {
    setState(() {
      _reviewing = null;
      _configuration = config;
      _clip = null;
      _order = order;
      _clips = clips;
    });
    return _test(config, order, clips: clips);
  }

  void _prepare(List<CompatibilityClip> clips) {
    final probe = widget.probeFactory(onVideo: _onVideo, onClip: _onClip);
    _probe = probe;
    _search = CompatibilitySearch(
      candidates: VideoCompatibility.candidates(),
      test: _tryCandidate,
      stopped: () => !mounted || _cancelled || probe.initializationTimedOut,
      clips: clips,
    );
  }

  void _start([List<CompatibilityClip> clips = CompatibilityClip.values]) {
    setState(() {
      _failed = _summary = _cancelled = false;
      _reviewing = null;
      _configuration = null;
      _clip = null;
      _order = 0;
      _prepare(clips);
    });
    unawaited(_run(clips));
  }

  Future<void> _run(List<CompatibilityClip> clips) async {
    final found = await _detect();
    if (!mounted) return;
    final picked = _picked;
    if (_closing || (_cancelled && picked == null)) return _close();
    if (picked == null && (found.isEmpty || _probe.initializationTimedOut)) {
      setState(() => _failed = true);
    } else {
      setState(() {
        // A cancelled retest leaves the earlier picks alone.
        if (!_cancelled) {
          _picked = {...?picked, ...found};
          _missed = {
            for (final format in VideoFormat.values)
              if (clips.any((clip) => clip.format == format)
                  ? !found.containsKey(format)
                  : _missed.contains(format))
                format,
          };
        }
        _cancelled = false;
        _summary = true;
      });
    }
    _focusMainAction();
  }

  /// Shows each format's best result, formats sharing a configuration
  /// together, until the viewer confirms one or none is left.
  Future<Map<VideoFormat, CompatibilityResult>> _detect() async {
    final found = <VideoFormat, CompatibilityResult>{};
    while (true) {
      final next = await _search.next();
      if (next == null || !mounted) return found;
      final (best, clips) = next;
      _Answer? answer;
      Map<CompatibilityClip, CompatibilityResult>? preview;
      do {
        answer = null;
        setState(() {
          _reviewing = _clips = clips;
          _configuration = best.config;
          _clip = null;
        });
        preview = await _test(
          best.config,
          best.order,
          clips: clips,
          review: () async => answer = await _ask(),
        );
        if (!mounted) return found;
      } while (answer == _Answer.again && !_cancelled);
      for (final clip in clips) {
        final result = preview?[clip];
        if (answer == _Answer.good && result != null) {
          found[clip.format] = result;
          _search.accept(clip);
        } else {
          _search.reject(clip);
        }
      }
    }
  }

  Future<_Answer?> _ask() async {
    if (!mounted || _cancelled) return null;
    final choice = Completer<_Answer>();
    setState(() => _choice = choice);
    _focusMainAction();
    final answer = await choice.future;
    if (mounted) setState(() => _choice = null);
    return answer;
  }

  void _focusMainAction() {
    if (context.input != InputMode.remote) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _actions.traversalDescendants.lastOrNull?.requestFocus();
    });
  }

  void _close() => Navigator.pop<DetectedFormats>(
    context,
    _picked?.map((format, result) => MapEntry(format, result.config)),
  );

  void _cancel() {
    if (_cancelled) return;
    if (_failed || _summary) return _close();
    setState(() => _cancelled = true);
    _probe.cancel();
    _answer(_Answer.wrong);
  }

  void _answer(_Answer answer) {
    final choice = _choice;
    if (choice != null && !choice.isCompleted) choice.complete(answer);
  }

  @override
  void dispose() {
    _cancelled = true;
    _probe.cancel();
    _answer(_Answer.wrong);
    _actions.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(AppLifecycleNotifier.provider, (_, state) {
      // A video waiting to be confirmed can keep waiting.
      if (!_onScreen(state) && _choice == null) _probe.interrupt();
    });
    ref.listen(playerSessionProvider.select((session) => session != null), (
      _,
      active,
    ) {
      if (!active) return;
      _closing = true;
      _cancel();
    });
    final colors = context.colors;
    final checking = _choice?.isCompleted == false && !_cancelled;
    final reviewing = _reviewing;
    final position = _clip == null ? 0 : _clips.indexOf(_clip!);
    final heading = _summary
        ? (_missed.isEmpty ? "You're all set" : 'Test finished')
        : _failed
        ? (_probe.initializationTimedOut
              ? 'Video compatibility test timed out'
              : 'No working option found')
        : reviewing != null
        ? (checking
              ? 'Did the video look right?'
              : (_clips.length == 1
                    ? 'Watch the test video'
                    : 'Watch clip ${position + 1} of ${_clips.length}'))
        : 'Testing video playback';
    final description = _summary
        ? 'This is how Sentorr will play each type of video on this device. If one looks wrong, test it again.'
        : _failed
        ? (_probe.initializationTimedOut
              ? 'The test video did not start. Your playback settings have not changed.'
              : 'Your playback settings have not changed. You can try again, or choose a video decoder yourself in Streaming settings.')
        : reviewing != null
        ? 'It should match the first picture below and move smoothly. Slight fuzziness is normal.'
        : _order == 0
        ? (_picked == null
              ? 'Finding what works best on this device. This usually takes under a minute, then you check the picture.'
              : 'Finding what works best, then you check the picture.')
        : 'Trying other ways to play ${_clips.map((clip) => clip.format.label).join(', ')}. This can take another minute.';
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _cancel();
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    heading,
                    style: context.type.title.copyWith(
                      color: colors.foreground,
                    ),
                  ),
                  const SizedBox(height: Space.s8),
                  Text(
                    description,
                    style: context.type.body.copyWith(
                      color: colors.foregroundSecondary,
                    ),
                  ),
                  if (_summary) ...[
                    const SizedBox(height: Space.s16),
                    PlaybackDetectionSummary(
                      picked: _picked!,
                      missed: _missed,
                      settings: ref.read(settingsProvider).streaming,
                      onRetest: (clip) => _start([clip]),
                    ),
                  ] else if (!_failed) ...[
                    const SizedBox(height: Space.s16),
                    PlaybackDetectionVideo(
                      video: _video,
                      onReplay: checking ? () => _answer(_Answer.again) : null,
                    ),
                    if (reviewing != null) ...[
                      const SizedBox(height: Space.s16),
                      const PlaybackDetectionGuide(),
                    ],
                    if (reviewing == null || !checking) ...[
                      const SizedBox(height: Space.s12),
                      LinearProgressIndicator(
                        value: _clips.isEmpty ? 0 : position / _clips.length,
                        color: colors.foreground,
                        backgroundColor: colors.surfaceInset,
                      ),
                    ],
                    const SizedBox(height: Space.s12),
                    Text(
                      [
                        _configuration?.detailedLabel ?? 'Preparing',
                        if (reviewing != null)
                          reviewing.map((clip) => clip.format.label).join(', ')
                        else
                          ?_clip?.label,
                      ].join(' · '),
                      style: context.type.caption.copyWith(
                        color: colors.foregroundMuted,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: Space.s24),
          Focus(
            focusNode: _actions,
            child: DialogActions(
              children: [
                if (_summary) ...[
                  SButton(label: 'Test all again', onPressed: _start),
                  SButton.primary(label: 'Done', onPressed: _close),
                ] else ...[
                  SButton.ghost(
                    label: _failed ? 'Close' : 'Cancel',
                    loading: _cancelled,
                    onPressed: _cancelled ? null : _cancel,
                  ),
                  if (_failed)
                    SButton.primary(label: 'Try again', onPressed: _start),
                ],
                if (checking) ...[
                  SButton(
                    label: "Something's wrong",
                    onPressed: () => _answer(_Answer.wrong),
                  ),
                  SButton.primary(
                    label: 'Looks good',
                    onPressed: () => _answer(_Answer.good),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
