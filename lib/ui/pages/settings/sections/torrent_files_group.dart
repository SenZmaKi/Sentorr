import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../player/session.dart';
import '../../../../player/stream/session_config.dart';
import '../../../../settings/models.dart';
import '../../../components/buttons.dart';
import '../../../components/confirm_dialog.dart';
import '../../../components/space_meter.dart';
import '../../../shared/layout/adaptive.dart';
import '../../../shared/open_folder.dart';
import '../../../shared/theme/theme.dart';
import '../../../shared/title_format.dart';
import '../limit_field.dart';
import '../settings_controls.dart';
import '../folder_accepted.dart';
import '../settings_group.dart';
import '../settings_search.dart';

typedef StreamingEdit = void Function(
  StreamingSettings Function(StreamingSettings) change,
);

/// Where streamed torrents are saved, how much space they may keep after
/// watching, and a way to free it, together.
class TorrentFilesGroup extends ConsumerWidget {
  const TorrentFilesGroup({
    super.key,
    required this.settings,
    required this.edit,
  });

  final StreamingSettings settings;
  final StreamingEdit edit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final budget = settings.torrentBudgetBytes;
    return SettingsGroup(
      title: 'Watched torrents',
      description:
          'Streams are saved while you watch; Downloads keeps its own '
          'folder and space',
      keywords: 'torrent files',
      children: [
        _FolderTile(custom: settings.torrentDirectory != null, edit: edit),
        SettingsTile(
          icon: Icons.data_usage_rounded,
          title: 'Space for watched torrents',
          subtitle: budget == 0
              ? 'Off; each torrent is deleted when playback ends'
              : 'Watching one again picks up what was already fetched; '
                    'the least recently watched are deleted to make room',
          keywords: 'keep recent cache reuse budget limit lru disk storage',
          trailing: LimitField(
            value: (budget / gigabyte).round(),
            presets: const {
              0: 'Off',
              5: '5 GB',
              10: '10 GB',
              20: '20 GB',
              50: '50 GB',
            },
            example: 30,
            min: 1,
            unit: 'GB',
            semanticLabel: 'Space for watched torrents',
            allow: (n) => confirmLowerLimit(context, () async {
              final bytes = await ref
                  .read(torrentCacheProvider)
                  .freedBy(n * gigabyte);
              if (bytes == 0) return null;
              return '${sizeLabel(bytes)} of watched torrents will be deleted '
                  '${n == 0 ? 'and none are kept from now on' : 'to fit $n GB'}. '
                  'Downloads stay.';
            }),
            onChanged: (n) =>
                edit((s) => s.copyWith(torrentBudgetBytes: n * gigabyte)),
          ),
          below: budget == 0 ? null : _KeptMeter(budget: budget),
        ),
        const _KeptTile(),
      ],
    );
  }
}

/// How much of the budget kept torrents fill.
class _KeptMeter extends ConsumerWidget {
  const _KeptMeter({required this.budget});
  final int budget;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final size = ref.watch(keptTorrentsSizeProvider).value;
    return Padding(
      padding: const EdgeInsets.only(top: Space.s8),
      child: SpaceMeter(
        budget: budget,
        segments: [SpaceSegment('Kept', size ?? 0, SpaceKind.reclaimable)],
      ),
    );
  }
}

class _FolderTile extends ConsumerWidget implements SettingsSearchable {
  const _FolderTile({required this.custom, required this.edit});

  final bool custom;
  final StreamingEdit edit;

  static const _title = 'Torrent folder';
  static const _keywords = 'stream location directory path save';

  @override
  bool matches(SettingsSearch? search) =>
      search == null || search.matches([_title, _keywords]);

  Future<void> _choose() async {
    final edit = this.edit;
    final path = await chooseFolder('Choose where torrents are saved');
    if (path != null && await folderAccepted(path)) {
      edit((s) => s.copyWith(torrentDirectory: path));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final path = ref.watch(torrentDirectoryProvider);
    return SettingsTile(
      icon: Icons.folder_outlined,
      title: _title,
      subtitle: custom
          ? 'Your folder; torrents already there stay'
          : 'Sentorr\'s own folder',
      trailing: Wrap(
        spacing: Space.s8,
        runSpacing: Space.s8,
        children: [
          // A TV has nothing to show folders with.
          if (context.input != InputMode.remote)
            SButton(label: 'Open', onPressed: () => openFolder(path)),
          SButton(label: 'Change', onPressed: _choose),
          if (custom)
            SButton.ghost(
              label: 'Reset',
              onPressed: () =>
                  edit((s) => s.copyWith(resetTorrentDirectory: true)),
            ),
        ],
      ),
      below: Text(
        path,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: context.type.technical.copyWith(
          color: context.colors.foregroundMuted,
        ),
      ),
    );
  }
}

/// Space kept torrents take, and a way to free it.
class _KeptTile extends ConsumerWidget implements SettingsSearchable {
  const _KeptTile();

  static const _title = 'Kept torrents';
  static const _keywords = 'clear delete space disk cache storage free';

  @override
  bool matches(SettingsSearch? search) =>
      search == null || search.matches([_title, _keywords]);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final playing = ref.watch(playerSessionProvider.select((s) => s != null));
    final size = ref.watch(keptTorrentsSizeProvider);
    return SettingsTile(
      icon: Icons.folder_delete_outlined,
      title: _title,
      subtitle: playing
          ? 'Close the player to clear torrents'
          : size.when(
              data: (bytes) =>
                  '${sizeLabel(bytes)} on disk; watching one '
                  'again starts over',
              loading: () => 'Measuring…',
              error: (_, _) => 'Size unknown',
            ),
      trailing: SButton(
        label: 'Clear',
        onPressed: playing
            ? null
            : () async {
                final ok = await confirm(
                  context,
                  title: 'Clear kept torrents?',
                  message:
                      'Downloaded torrent files are deleted. Other files in '
                      'your torrent folder are left alone.',
                  confirmLabel: 'Clear',
                );
                if (!ok) return;
                await ref
                    .read(torrentCacheProvider)
                    .clear(ref.read(torrentRootsProvider));
                ref.invalidate(keptTorrentsSizeProvider);
              },
      ),
    );
  }
}
