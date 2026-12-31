import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../home/series_updates.dart';
import '../../components/buttons.dart';
import '../../components/remote/remote.dart';
import '../../shared/play_route.dart';
import '../../shared/theme/theme.dart';
import '../../shared/title_format.dart';
import '../../shared/title_route.dart';
import '../home/new_episodes_shelf.dart';
import '../settings/settings_group.dart';

/// The releases the New episodes count stands for, one row per series, and
/// how complete that count is.
class NewReleasesGroup extends ConsumerWidget {
  const NewReleasesGroup({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final releases = ref.watch(newReleasesProvider).value ?? const [];
    final check = ref.watch(releaseCheckProvider);
    final failed = check.failed;
    return FocusGroup.column(
      itemCount: releases.length + (failed.isEmpty ? 0 : 1),
      child: SettingsGroup(
        title: 'New episodes',
        description: check.checking > 0
            ? 'Checking ${check.checking} more series'
            : releases.isNotEmpty || failed.isNotEmpty
            ? null
            : 'Nothing new right now. Episodes show up here once they air',
        children: [
          for (final (i, r) in releases.indexed)
            FocusItem(
              key: ValueKey(r.update.series.id),
              index: i,
              id: r.update.series.id,
              child: _Release(r),
            ),
          if (failed.isNotEmpty)
            FocusItem(
              key: const ValueKey('failed'),
              index: releases.length,
              id: 'failed',
              child: SettingsTile(
                icon: Icons.error_outline_rounded,
                title: 'Couldn’t check ${failedSeriesLabel(failed)}',
                subtitle: 'There may be new episodes not shown here',
                trailing: SButton(label: 'Retry', onPressed: ref.retryReleases),
              ),
            ),
        ],
      ),
    );
  }
}

class _Release extends ConsumerWidget {
  const _Release(this.release);
  final NewRelease release;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final series = release.update.series;
    final (next, count) = (release.next, release.episodes.length);
    final code = episodeCode(next.number.season, next.number.episode);
    return SettingsTile(
      icon: Icons.new_releases_outlined,
      title: series.title,
      subtitle: [
        if (release.newSeason) 'New season',
        count == 1
            ? '$code ${next.episode.title.title}'
            : '$count episodes from $code',
        'Aired ${relativeDay(release.update.aired)}',
      ].join(' · '),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: Space.s8,
        children: [
          SIconButton(
            icon: Icons.info_outline_rounded,
            tooltip: 'Show ${series.title}',
            onPressed: () => ref.openTitle(
              series,
              season: next.number.season,
              episodeId: next.episode.title.id,
            ),
          ),
          SButton(
            label: 'Play $code',
            icon: Icons.play_arrow_rounded,
            onPressed: () => ref.playEpisode(
              series,
              next.episode,
              season: next.number.season,
            ),
          ),
        ],
      ),
    );
  }
}
