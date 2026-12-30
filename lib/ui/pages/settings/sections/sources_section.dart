import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../settings/notifier.dart';
import '../../../../shared/source_directory/repository.dart';
import '../../../../torrents/filters.dart';
import '../../../../torrents/models.dart';
import '../../../components/buttons.dart';
import '../../../components/source_icon.dart';
import '../../../components/toggle.dart';
import '../settings_group.dart';
import '../settings_search.dart';

String _about(TorrentSourceId id) => switch (id) {
  TorrentSourceId.pirateBay => 'Movies and series from a large general index',
  TorrentSourceId.yts => 'Movies only, small encodes',
  TorrentSourceId.bitsearch => 'Movies and series from a search aggregator',
  TorrentSourceId.nyaa =>
    'English-translated anime, searched for Animation titles',
};

/// The sites searched, and the list of where to reach them.
class SourcesSection extends ConsumerWidget {
  const SourcesSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sources = ref.watch(settingsProvider.select((s) => s.sources));
    final on = TorrentSourceId.values.where(sources.enabled).length;
    return SettingsGroup(
      title: 'Sources',
      description: 'Sites searched together for every play and download',
      keywords: 'torrent search',
      children: [
        for (final id in TorrentSourceId.values)
          SettingsTile(
            leading: SourceIcon(id),
            title: id.label,
            subtitle: sources.enabled(id) && on == 1
                ? '${_about(id)}. At least one source stays on'
                : _about(id),
            keywords: 'site search',
            trailing: SToggle(
              value: sources.enabled(id),
              semanticLabel: 'Search ${id.label}',
              // The last source can't be turned off; nothing would be found.
              onChanged: sources.enabled(id) && on == 1
                  ? null
                  : (v) => ref
                        .read(settingsProvider.notifier)
                        .update(
                          (s) => s.copyWith(sources: s.sources.toggled(id, v)),
                        ),
            ),
          ),
        const _AddressesTile(),
      ],
    );
  }
}

/// The list of where to reach the sites, and what refreshing it found.
class _AddressesTile extends ConsumerStatefulWidget
    implements SettingsSearchable {
  const _AddressesTile();

  static const _title = 'Site addresses';
  static const _keywords =
      'source directory endpoints domains mirrors blocked refresh';

  @override
  bool matches(SettingsSearch? search) =>
      search == null || search.matches([_title, _keywords]);

  @override
  ConsumerState<_AddressesTile> createState() => _AddressesTileState();
}

class _AddressesTileState extends ConsumerState<_AddressesTile> {
  DirectoryRefresh? _result;
  bool _checking = false;

  Future<void> _refresh() async {
    setState(() => _checking = true);
    final result = await ref.read(sourceDirectoryProvider.notifier).refresh();
    if (!mounted) return;
    setState(() {
      _checking = false;
      _result = result;
    });
  }

  @override
  Widget build(BuildContext context) {
    final version = ref.watch(sourceDirectoryProvider).version;
    final list = version == 0 ? 'The built-in list' : 'List version $version';
    return SettingsTile(
      icon: Icons.dns_outlined,
      title: _AddressesTile._title,
      subtitle: _checking
          ? 'Checking…'
          : switch (_result) {
              null => '$list; checked for moved sites at startup',
              (changed: _, :final problem?) => problem,
              (changed: true, problem: _) => 'Updated to version $version',
              _ => '$list is up to date',
            },
      trailing: SButton(
        label: 'Refresh',
        loading: _checking,
        onPressed: _checking ? null : _refresh,
      ),
    );
  }
}
