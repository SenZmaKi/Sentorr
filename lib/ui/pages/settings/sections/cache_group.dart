import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../app/services.dart';
import '../../../../settings/models.dart';
import '../../../../settings/notifier.dart';
import '../../../../shared/persistence/directory_size.dart';
import '../../../components/buttons.dart';
import '../../../components/confirm_dialog.dart';
import '../../../shared/title_format.dart';
import '../limit_field.dart';
import '../settings_controls.dart';
import '../settings_group.dart';
import 'skip_data_tile.dart';

class _Usage {
  const _Usage(this.images, this.http);
  final int images, http;
}

/// What is kept so pages load faster, how much of it, and ways to clear it.
class CacheGroup extends ConsumerStatefulWidget {
  const CacheGroup({super.key});

  @override
  ConsumerState<CacheGroup> createState() => _CacheGroupState();
}

class _CacheGroupState extends ConsumerState<CacheGroup> {
  late Future<_Usage> _usage = _measure();

  Future<_Usage> _measure() async {
    final paths = ref.read(appPathsProvider);
    return _Usage(
      await directorySize(paths.imageCacheDirectory),
      await directorySize(paths.networkCacheDirectory),
    );
  }

  Future<void> _clear(
    String what,
    String message,
    Future<void> Function() action,
  ) async {
    final ok = await confirm(
      context,
      title: 'Clear $what?',
      message: message,
      confirmLabel: 'Clear',
    );
    if (!ok) return;
    await action();
    if (mounted) setState(() => _usage = _measure());
  }

  /// Applies a changed limit, then measures what trimming to it left.
  Future<void> _limit(AppSettings Function(AppSettings) change) async {
    final network = ref.read(networkClientProvider);
    await ref.read(settingsProvider.notifier).update(change);
    await network.trimCache();
    if (mounted) setState(() => _usage = _measure());
  }

  @override
  Widget build(BuildContext context) {
    final limit = ref.watch(
      settingsProvider.select((s) => s.imageCacheMaxBytes),
    );
    final networkLimit = ref.watch(
      settingsProvider.select((s) => s.cache.maxBytes),
    );
    return FutureBuilder(
      future: _usage,
      builder: (context, snapshot) {
        final usage = snapshot.data;
        String size(int Function(_Usage) of) =>
            usage == null ? 'Measuring…' : sizeLabel(of(usage));
        return SettingsGroup(
          title: 'Cache',
          description:
              'Kept so pages load faster. Clearing never touches '
              'settings, progress or downloads; watched torrents have '
              'their own space above',
          keywords: 'free space disk',
          children: [
            SettingsTile(
              icon: Icons.image_outlined,
              title: 'Image cache limit',
              subtitle: 'Posters and backdrops; using ${size((u) => u.images)}',
              keywords: 'artwork posters size maximum',
              trailing: LimitField(
                value: (limit / megabyte).round(),
                presets: const {0: 'Unlimited'},
                example: 100,
                min: 10,
                unit: 'MB',
                semanticLabel: 'Image cache limit',
                onChanged: (n) =>
                    _limit((s) => s.copyWith(imageCacheMaxBytes: n * megabyte)),
              ),
            ),
            SettingsTile(
              icon: Icons.hide_image_outlined,
              title: 'Clear image cache',
              subtitle:
                  '${size((u) => u.images)}; artwork downloads again as '
                  'you browse',
              keywords: 'artwork posters free',
              trailing: SButton(
                label: 'Clear',
                onPressed: () => _clear(
                  'image cache',
                  'Artwork downloads again as you browse.',
                  () => ref.read(imageCacheProvider).emptyCache(),
                ),
              ),
            ),
            SettingsTile(
              icon: Icons.cloud_download_outlined,
              title: 'Network cache limit',
              subtitle:
                  'Catalog pages and searches, kept for speed and '
                  'offline use; using ${size((u) => u.http)}',
              keywords: 'http responses catalog imdb offline size maximum',
              trailing: LimitField(
                value: (networkLimit / megabyte).round(),
                presets: const {0: 'Unlimited'},
                example: 50,
                min: 5,
                unit: 'MB',
                semanticLabel: 'Network cache limit',
                onChanged: (n) => _limit(
                  (s) => s.copyWith(cache: s.cache.withMaxBytes(n * megabyte)),
                ),
              ),
            ),
            SettingsTile(
              icon: Icons.http_rounded,
              title: 'Clear network cache',
              subtitle:
                  '${size((u) => u.http)}; catalog pages and searches '
                  'load fresh',
              keywords: 'http responses catalog imdb torrent search free',
              trailing: SButton(
                label: 'Clear',
                onPressed: () => _clear(
                  'network cache',
                  'Catalog pages and searches load fresh next time, '
                      'and are unavailable offline until then.',
                  () => ref.read(networkClientProvider).clearCache(),
                ),
              ),
            ),
            const SkipDataTile(),
          ],
        );
      },
    );
  }
}
