import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../player/track_labels.dart';
import '../../../../settings/models.dart';
import '../../../../settings/notifier.dart';
import '../../../components/toggle.dart';
import '../limit_field.dart';
import '../settings_controls.dart';
import '../settings_group.dart';
import 'playback_detection_tile.dart';
import 'skip_group.dart';
import 'torrent_files_group.dart';
import 'video_formats_tile.dart';

class StreamingSection extends ConsumerWidget {
  const StreamingSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider.select((s) => s.streaming));
    final notifier = ref.read(settingsProvider.notifier);
    final video = s.videoCompatibility.normalized();
    final renderers = VideoCompatibility.renderers();
    void edit(StreamingSettings Function(StreamingSettings) change) =>
        notifier.update((a) => a.copyWith(streaming: change(a.streaming)));
    return Column(
      children: [
        SettingsGroup(
          title: 'Playback',
          children: [
            SettingsTile(
              icon: Icons.replay_rounded,
              title: 'Resume rewind',
              subtitle: 'Seconds replayed when continuing media or reopening the app. Disabled resumes at the saved position',
              keywords:
                  'auto resume delay continue watching seconds rewind recovery',
              trailing: LimitField(
                value: s.resumeRewindSeconds,
                presets: const {0: 'Disabled'},
                example: 5,
                min: 1,
                unit: 's',
                semanticLabel: 'Resume rewind',
                onChanged: (n) =>
                    edit((s) => s.copyWith(resumeRewindSeconds: n)),
              ),
            ),
            SettingsTile(
              icon: Icons.closed_caption_outlined,
              title: 'Enable captions by default',
              subtitle: 'Applies when playback starts. You can change captions in the player',
              keywords: 'subtitles captions on off',
              trailing: SToggle(
                value: s.captionsEnabled,
                semanticLabel: 'Enable captions by default',
                onChanged: (v) => edit((s) => s.copyWith(captionsEnabled: v)),
              ),
            ),
            SettingsTile(
              icon: Icons.translate_rounded,
              title: 'Preferred subtitle language',
              subtitle: 'Used when captions are enabled. Falls back to the first available track',
              keywords: 'captions subtitles automatic language',
              trailing: ChoiceField<String>(
                value: s.subtitleLanguage,
                options: {
                  '',
                  ...subtitleLanguages,
                  if (s.subtitleLanguage.isNotEmpty) s.subtitleLanguage,
                }.toList(),
                labelOf: (language) =>
                    language.isEmpty ? 'Any language' : language,
                semanticLabel: 'Preferred subtitle language',
                onChanged: (language) =>
                    edit((s) => s.copyWith(subtitleLanguage: language)),
              ),
            ),
            SettingsTile(
              icon: Icons.translate_rounded,
              title: 'Preferred audio language',
              subtitle:
                  'Used when playback starts. Falls back to the file default',
              keywords: 'audio tracks automatic language',
              trailing: ChoiceField<String>(
                value: s.audioLanguage,
                options: {
                  '',
                  ...subtitleLanguages,
                  if (s.audioLanguage.isNotEmpty) s.audioLanguage,
                }.toList(),
                labelOf: (language) =>
                    language.isEmpty ? 'Any language' : language,
                semanticLabel: 'Preferred audio language',
                onChanged: (language) =>
                    edit((s) => s.copyWith(audioLanguage: language)),
              ),
            ),
            SettingsTile(
              icon: Icons.pause_circle_outline_rounded,
              title: 'Pause when leaving the app',
              subtitle:
                  'Resumes when you return. Pop-out playback keeps playing',
              keywords: 'focus background alt tab resume',
              trailing: SToggle(
                value: s.pauseOnFocusLoss,
                semanticLabel: 'Pause when leaving the app',
                onChanged: (v) => edit((s) => s.copyWith(pauseOnFocusLoss: v)),
              ),
            ),
          ],
        ),
        SettingsGroup(
          title: 'Video compatibility',
          keywords:
              'playback decoding rendering graphics GPU hardware acceleration',
          description: 'How this device decodes and displays video, unless a format has its own settings',
          children: [
            SettingsTile(
              icon: Icons.memory_rounded,
              title: 'Video decoder',
              subtitle: 'Auto falls back to software for videos the hardware can\'t decode. Hardware copy can help with compatibility. Software uses the CPU',
              keywords:
                  'hardware acceleration mediacodec codec cpu graphics copy',
              trailing: ChoiceField<VideoDecoderMode>(
                value: video.decoder,
                options: VideoCompatibility.decoders(),
                width: 208,
                labelOf: (mode) => autoLabel(
                  mode.label,
                  mode == VideoDecoderMode.auto,
                  video
                      .copyWith(decoder: VideoDecoderMode.auto)
                      .resolve()
                      .decoder()
                      .label,
                ),
                semanticLabel: 'Video decoder',
                onChanged: (mode) => edit(
                  (s) => s.copyWith(
                    videoCompatibility: s.videoCompatibility
                        .normalized()
                        .copyWith(decoder: mode),
                  ),
                ),
              ),
            ),
            if (renderers.length > 1)
              SettingsTile(
                icon: Icons.monitor_rounded,
                title: 'Video renderer',
                subtitle: video.resolve().isDirect
                    ? 'Direct surface bypasses GPU video rendering, except for videos that need it. Screenshots and frame-based credits detection are unavailable'
                    : 'Direct surface can help with video corruption on some TVs',
                keywords: 'surface gpu rendering Android TV green screen stripes corruption',
                trailing: ChoiceField<VideoRendererMode>(
                  value: video.renderer,
                  options: renderers,
                  width: 208,
                  labelOf: (mode) => autoLabel(
                    mode.label,
                    mode == VideoRendererMode.auto,
                    video
                        .copyWith(renderer: VideoRendererMode.auto)
                        .resolve()
                        .renderer
                        .label,
                  ),
                  semanticLabel: 'Video renderer',
                  onChanged: (mode) => edit(
                    (s) => s.copyWith(
                      videoCompatibility: s.videoCompatibility
                          .normalized()
                          .copyWith(renderer: mode),
                    ),
                  ),
                ),
              ),
            const VideoFormatsTile(),
            const PlaybackDetectionTile(),
          ],
        ),
        const SkipGroup(),
        SettingsGroup(
          title: 'Buffering',
          description:
              'How far streams stay ahead of the video, and how long '
              'a slow torrent gets',
          children: [
            SettingsTile(
              icon: Icons.fast_forward_outlined,
              title: 'Download ahead',
              subtitle: 'Approximate minutes ahead saved to disk, or the entire file while open, even when paused. Changes apply immediately',
              keywords: 'buffer prefetch stutter minutes entire file unlimited',
              trailing: LimitField(
                value: s.limitDownloadAhead ? s.downloadAheadMinutes : 0,
                presets: const {0: 'Entire file'},
                example: 10,
                min: 1,
                unit: 'min',
                semanticLabel: 'Download ahead',
                onChanged: (n) => edit(
                  (s) => s.copyWith(
                    limitDownloadAhead: n != 0,
                    downloadAheadMinutes: n == 0 ? s.downloadAheadMinutes : n,
                  ),
                ),
              ),
            ),
            SettingsTile(
              icon: Icons.play_circle_outline,
              title: 'Playback resume buffer',
              subtitle: 'Seconds of playable video needed before starting or resuming after buffering. More can reduce repeated stalls. Applies to the active player',
              keywords: 'buffer threshold wait stutter resume seconds',
              trailing: NumberField(
                value: s.playbackResumeBufferSeconds,
                min: 1,
                max: 60,
                unit: 's',
                semanticLabel: 'Playback resume buffer in seconds',
                onSubmitted: (n) =>
                    edit((s) => s.copyWith(playbackResumeBufferSeconds: n)),
              ),
            ),
            SettingsTile(
              icon: Icons.play_circle_outline,
              title: 'Player forward buffer',
              subtitle:
                  'Video held in memory ahead of playback. 128 MiB suits most '
                  'devices. Applies to the active player',
              keywords: 'memory ram cache',
              trailing: LimitField(
                value: s.playerForwardBufferMiB,
                presets: const {64: '64 MiB', 128: '128 MiB', 256: '256 MiB'},
                example: 200,
                min: 1,
                max: StreamingSettings.maxForwardBufferMiB,
                unit: 'MiB',
                semanticLabel: 'Player forward buffer',
                onChanged: (n) =>
                    edit((s) => s.copyWith(playerForwardBufferMiB: n)),
              ),
            ),
            SettingsTile(
              icon: Icons.replay_rounded,
              title: 'Player backward buffer',
              subtitle:
                  'Played video kept in memory, so jumping back is instant',
              keywords: 'memory ram cache seek',
              trailing: LimitField(
                value: s.playerBackwardBufferMiB,
                presets: const {
                  0: 'Off',
                  32: '32 MiB',
                  64: '64 MiB',
                  128: '128 MiB',
                },
                example: 100,
                min: 1,
                max: StreamingSettings.maxBackwardBufferMiB,
                unit: 'MiB',
                semanticLabel: 'Player backward buffer',
                onChanged: (n) =>
                    edit((s) => s.copyWith(playerBackwardBufferMiB: n)),
              ),
            ),
            SettingsTile(
              icon: Icons.hourglass_empty_rounded,
              title: 'Connection timeout',
              subtitle:
                  'How long to wait for a torrent\'s file list '
                  'before giving up; applies to new streams',
              keywords: 'metadata magnet peers',
              trailing: NumberField(
                value: s.metadataTimeoutSeconds,
                min: 5,
                max: 600,
                unit: 's',
                semanticLabel: 'Connection timeout in seconds',
                onSubmitted: (n) =>
                    edit((s) => s.copyWith(metadataTimeoutSeconds: n)),
              ),
            ),
            SettingsTile(
              icon: Icons.timer_off_outlined,
              title: 'Stall timeout',
              subtitle:
                  'How long playback waits on a piece before the '
                  'torrent counts as failed; applies to new streams',
              keywords: 'piece buffering stuck frozen',
              trailing: NumberField(
                value: s.pieceTimeoutSeconds,
                min: 5,
                max: 600,
                unit: 's',
                semanticLabel: 'Stall timeout in seconds',
                onSubmitted: (n) =>
                    edit((s) => s.copyWith(pieceTimeoutSeconds: n)),
              ),
            ),
          ],
        ),
        TorrentFilesGroup(settings: s, edit: edit),
      ],
    );
  }
}
