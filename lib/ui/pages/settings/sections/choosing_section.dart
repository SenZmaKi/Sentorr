import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../settings/models.dart';
import '../../../../settings/notifier.dart';
import '../../../components/select.dart';
import '../../../components/toggle.dart';
import '../limit_field.dart';
import '../settings_controls.dart';
import '../settings_group.dart';

const _languages = {
  'en': 'English',
  'fr': 'French',
  'es': 'Spanish',
  'de': 'German',
  'it': 'Italian',
  'ja': 'Japanese',
  'hi': 'Hindi',
};

String _resolution(int r) => r == 2160 ? '2160p (4K)' : '${r}p';

/// How a torrent is picked for a title, whether it is played or downloaded,
/// and when you see the pick first.
class ChoosingSection extends ConsumerWidget {
  const ChoosingSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(settingsProvider.select((s) => s.torrents));
    final reviewDownloads = ref.watch(
      settingsProvider.select((s) => s.downloads.reviewMatches),
    );
    final countDownloads = ref.watch(
      settingsProvider.select((s) => s.downloads.countDown),
    );
    final notifier = ref.read(settingsProvider.notifier);
    void edit(TorrentSettings Function(TorrentSettings) change) =>
        notifier.update((s) => s.copyWith(torrents: change(s.torrents)));
    return Column(
      children: [
        SettingsGroup(
          title: 'Choosing a torrent',
          description: 'What Sentorr looks for when you play or download',
          keywords: 'release pick match',
          children: [
            SettingsTile(
              icon: Icons.high_quality_outlined,
              title: 'Preferred quality',
              subtitle: 'The closest one is used when this isn\'t available',
              keywords: 'video hd uhd full hd resolution',
              trailing: ChoiceField<int>(
                value: t.preferredResolution,
                options: TorrentSettings.resolutions,
                labelOf: _resolution,
                semanticLabel: 'Preferred quality',
                onChanged: (r) =>
                    edit((t) => t.copyWith(preferredResolution: r)),
              ),
            ),
            SettingsTile(
              icon: Icons.translate_rounded,
              title: 'Release languages',
              keywords: 'audio dubs tracks language filter',
              subtitle:
                  'Releases in one of these come first; ones naming only '
                  'others are left out. To pick a file\'s audio track, see '
                  'Preferred audio language in Audio & subtitles',
              trailing: SizedBox(
                width: 168,
                child: SSelect<String>(
                  options: _languages.keys.toList(),
                  selected: t.languages,
                  labelOf: (code) => _languages[code] ?? code,
                  multiple: true,
                  placeholder: 'Any',
                  onClear: () => edit((t) => t.copyWith(languages: {})),
                  semanticLabel: 'Release languages',
                  onSelected: (code) => edit(
                    (t) => t.copyWith(
                      languages: t.languages.contains(code)
                          ? ({...t.languages}..remove(code))
                          : {...t.languages, code},
                    ),
                  ),
                ),
              ),
            ),
            SettingsTile(
              icon: Icons.group_outlined,
              title: 'Minimum seeders',
              subtitle: 'Releases with fewer are never offered',
              keywords: 'peers availability health dead',
              trailing: LimitField(
                value: t.minimumSeeders,
                presets: const {1: 'Any'},
                example: 5,
                min: 2,
                unit: 'seeders',
                semanticLabel: 'Minimum seeders',
                onChanged: (n) => edit((t) => t.copyWith(minimumSeeders: n)),
              ),
            ),
            SettingsTile(
              icon: Icons.layers_outlined,
              title: 'Consider season packs',
              subtitle: t.includeBatchCandidates
                  ? 'An episode can come from a whole season or series '
                        'torrent when it is better or better seeded'
                  : 'Episodes only come from single-episode torrents',
              keywords: 'batch complete series bundle',
              trailing: SToggle(
                value: t.includeBatchCandidates,
                semanticLabel: 'Consider season packs',
                onChanged: (v) =>
                    edit((t) => t.copyWith(includeBatchCandidates: v)),
              ),
            ),
          ],
        ),
        SettingsGroup(
          title: 'Confirming a match',
          description:
              'Close matches and misses always wait for you; exact matches '
              'and copies on your other devices can go ahead on their own',
          keywords: 'review show before',
          children: [
            SettingsTile(
              icon: Icons.play_circle_outline_rounded,
              title: 'Show before playing',
              subtitle: t.reviewExactMatches
                  ? 'You see an exact match first and can pick another'
                  : 'An exact match plays straight away',
              keywords: 'show the torrent watch ask confirm review pick',
              trailing: SToggle(
                value: t.reviewExactMatches,
                semanticLabel: 'Show the torrent before playing',
                onChanged: (v) =>
                    edit((t) => t.copyWith(reviewExactMatches: v)),
              ),
            ),
            SettingsTile(
              icon: Icons.download_rounded,
              title: 'Show before downloading',
              subtitle: reviewDownloads
                  ? 'You see exact matches first and can pick others'
                  : 'Exact matches download straight away',
              keywords: 'show torrents season batch ask confirm review pick',
              trailing: SToggle(
                value: reviewDownloads,
                semanticLabel: 'Show torrents before downloading',
                onChanged: (v) => notifier.update(
                  (s) => s.copyWith(
                    downloads: s.downloads.copyWith(reviewMatches: v),
                  ),
                ),
              ),
            ),
            SettingsTile(
              icon: Icons.timer_outlined,
              title: 'Count down to playing',
              subtitle: t.countDownToPlay
                  ? 'What is shown plays on its own unless you step in'
                  : 'What is shown waits until you press Play',
              keywords: 'auto action countdown autoplay stream wait disable',
              trailing: SToggle(
                value: t.countDownToPlay,
                semanticLabel: 'Count down to playing',
                onChanged: (v) => edit((t) => t.copyWith(countDownToPlay: v)),
              ),
            ),
            SettingsTile(
              icon: Icons.timer_outlined,
              title: 'Count down to downloading',
              subtitle: countDownloads
                  ? 'What is shown downloads or copies on its own unless you '
                        'step in'
                  : 'What is shown waits until you press Download or Copy',
              keywords: 'auto action countdown copy device wait disable',
              trailing: SToggle(
                value: countDownloads,
                semanticLabel: 'Count down to downloading',
                onChanged: (v) => notifier.update(
                  (s) =>
                      s.copyWith(downloads: s.downloads.copyWith(countDown: v)),
                ),
              ),
            ),
            SettingsTile(
              icon: Icons.hourglass_bottom_rounded,
              title: 'Countdown length',
              subtitle:
                  'How long prompts that count down wait before going ahead',
              disabledBecause: t.countDownToPlay || countDownloads
                  ? null
                  : 'Neither playing nor downloading counts down',
              keywords:
                  'auto action delay wait seconds timeout autoplay copy '
                  'device',
              trailing: NumberField(
                value: t.autoActionDelaySeconds,
                min: TorrentSettings.minAutoActionDelay,
                max: TorrentSettings.maxAutoActionDelay,
                unit: 's',
                semanticLabel: 'Countdown length in seconds',
                onSubmitted: (n) =>
                    edit((t) => t.copyWith(autoActionDelaySeconds: n)),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
