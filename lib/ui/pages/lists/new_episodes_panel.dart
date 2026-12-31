import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../following/auto_downloads.dart';
import '../../../following/models.dart';
import '../../../following/notifier.dart';
import '../../../following/releases.dart';
import '../../../following/tracked.dart';
import '../../../lists/models.dart';
import '../../../lists/notifier.dart';
import '../../../settings/models.dart';
import '../../../settings/notifier.dart';
import '../../components/buttons.dart';
import '../../components/motion.dart';
import '../../components/remote/remote.dart';
import '../../components/title_link.dart';
import '../../components/toggle.dart';
import '../../components/skeleton.dart';
import '../../shared/theme/theme.dart';
import '../../../lists/series_standing.dart';
import '../../shared/list_removal.dart';
import '../../shared/standing_label.dart';
import '../../shared/title_format.dart';
import '../settings/settings_category.dart';
import '../settings/settings_group.dart';
import 'browse_titles.dart';
import 'list_filter.dart';
import 'new_releases_group.dart';
import '../settings/settings_page.dart';

/// "Season 2 done · Watched Yesterday", "On S2 E5 · Watched Today" or
/// "Added Today"; before [standing] is known, the episode watched last.
/// [last] is any viewing of the series, a rewatch of an old episode included.
String _reachedLine(
  FollowedSeries s,
  SeriesStanding? standing,
  DateTime last, {
  required bool rewatching,
}) => s.manual
    ? 'Added ${relativeDay(s.watchedAt)}'
    : [
        if (rewatching) 'Rewatching',
        if (standing != null)
          standingLabel(standing)
        else
          '${s.place!.finished ? 'Seen' : 'On'} '
              '${episodeCode(s.place!.number.season, s.place!.number.episode)}',
        'Watched ${relativeDay(last)}',
      ].join(' · ');

/// What came out lately in the viewer's series, then each series' switches
/// for hearing about new episodes and downloading them. A sliver.
class NewEpisodesPanel extends ConsumerStatefulWidget {
  const NewEpisodesPanel({super.key});

  @override
  ConsumerState<NewEpisodesPanel> createState() => _NewEpisodesPanelState();
}

class _NewEpisodesPanelState extends ConsumerState<NewEpisodesPanel> {
  /// Rows built at once; each looks its series up.
  static const _page = 25;
  int _limit = _page;

  @override
  Widget build(BuildContext context) {
    final tracked = ref.watch(trackedSeriesProvider);
    final completed = [
      for (final s in ref.watch(completedSeriesProvider))
        if (mayHaveNews(s) && !s.manual) s,
    ];
    if (tracked.isEmpty && completed.isEmpty) {
      return const SliverToBoxAdapter(child: _Empty());
    }
    final filter = ref.watch(listFilterProvider);
    List<FollowedSeries> found(List<FollowedSeries> all) => [
      for (final s in all)
        if (filter.matches(s.series.title)) s,
    ];
    final watching = found(tracked), done = found(completed);
    final shown = watching.take(_limit).toList();
    final shownDone = done.take(_limit - shown.length).toList();
    final more =
        watching.length + done.length - shown.length - shownDone.length;
    final rows = shown.length + shownDone.length;
    return SliverToBoxAdapter(
      child: Reveal(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const NewReleasesGroup(),
            if (tracked.length + completed.length >= ListFilterBar.worthwhile ||
                filter.words.isNotEmpty)
              const ListFilterBar(arrange: false),
            if (watching.isEmpty && done.isEmpty) const NoListMatches(),
            // Focus goes to a neighbour when a series leaves, and to the first
            // of those shown when the last of them are.
            FocusGroup.column(
              itemCount: rows + (more > 0 ? 1 : 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (shown.isNotEmpty)
                    SettingsGroup(
                      title: 'Series you are watching',
                      description:
                          'Checked as episodes air. Turn on notifications and '
                          'downloads for each; the defaults are in Settings',
                      trailing: SIconButton(
                        icon: Icons.settings_outlined,
                        tooltip: 'Download defaults in Settings',
                        onPressed: () =>
                            ref.openSettings(SettingsCategory.downloads),
                      ),
                      children: [
                        for (final (i, s) in shown.indexed) _item(i, s),
                      ],
                    ),
                  if (shownDone.isNotEmpty)
                    SettingsGroup(
                      title: 'Completed, may return',
                      description:
                          'You hear about new seasons of these. Playing one moves '
                          'the series back to Watching',
                      children: [
                        for (final (i, s) in shownDone.indexed)
                          _item(shown.length + i, s, completed: true),
                      ],
                    ),
                  if (more > 0)
                    Center(
                      child: FocusItem(
                        index: rows,
                        id: 'more',
                        child: SButton(
                          label: 'Show $more more',
                          onPressed: () => setState(() => _limit += _page),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _item(int i, FollowedSeries s, {bool completed = false}) => FocusItem(
    key: ValueKey(s.id),
    index: i,
    id: s.id,
    child: SeriesSwitches(s, completed: completed),
  );
}

/// One series' new-episode switches. A [completed] one only notifies.
class SeriesSwitches extends ConsumerWidget {
  const SeriesSwitches(this.series, {super.key, this.completed = false});

  final FollowedSeries series;
  final bool completed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = series;
    final f = ref.watch(settingsProvider.select((s) => s.following));
    final notifier = ref.read(followedSeriesProvider.notifier);
    return SettingsTile(
      icon: Icons.live_tv_outlined,
      title: s.series.title,
      titleLink: TitleLink(
        title: s.series,
        child: Text(
          s.series.title,
          style: context.type.label.copyWith(color: context.colors.foreground),
        ),
      ),
      subtitleContent: _StandingSubtitle(series: s),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: Space.s8,
        children: [
          SIconButton(
            icon: s.notify
                ? Icons.notifications_active_outlined
                : Icons.notifications_off_outlined,
            tooltip: s.notify
                ? 'Stop notifying about new episodes'
                : 'Notify about new episodes',
            selected: s.notify,
            onPressed: () => notifier.setNotify(s.id, !s.notify),
          ),
          if (f.autoDownload != AutoDownload.off && !completed)
            Tooltip(
              message: 'Download new episodes',
              child: SToggle(
                value: f.downloads(s.autoDownload),
                semanticLabel: 'Download new episodes of ${s.series.title}',
                onChanged: (v) async {
                  await notifier.setAutoDownload(s.id, v);
                  if (v) ref.read(autoDownloadsProvider).check(s.id);
                },
              ),
            ),
          if (!completed)
            SIconButton(
              icon: Icons.close_rounded,
              tooltip: 'Remove from lists',
              onPressed: () => removeFromLists(context, s.series),
            ),
        ],
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty();

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.only(top: Space.s64),
      child: Reveal(
        child: Column(
          children: [
            Icon(
              Icons.notifications_none_rounded,
              size: 40,
              color: c.foregroundMuted,
            ),
            const SizedBox(height: Space.s12),
            Text(
              'No series to check',
              textAlign: TextAlign.center,
              style: context.type.subtitle.copyWith(color: c.foreground),
            ),
            const SizedBox(height: Space.s4),
            Text(
              'Series on Watching are checked for new episodes, and completed '
              'ones for new seasons.',
              textAlign: TextAlign.center,
              style: context.type.bodySmall.copyWith(
                color: c.foregroundSecondary,
              ),
            ),
            const BrowseTitles(),
          ],
        ),
      ),
    );
  }
}

class _StandingSubtitle extends ConsumerWidget {
  const _StandingSubtitle({required this.series});
  final FollowedSeries series;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(seriesStandingProvider(series.id));
    if (!series.manual && status.isLoading && !status.hasValue) {
      return const Skeleton.text(sample: 'Up next S99 E99 · Yesterday');
    }
    final last = ref.watch(lastWatchedProvider.select((all) => all[series.id]));
    final rewatching =
        ref.watch(watchStatusProvider(series.id)) == WatchStatus.rewatching;
    return Text(
      status.hasError && !status.hasValue
          ? 'Couldn’t check episodes'
          : _reachedLine(
              series,
              status.value,
              last ?? series.watchedAt,
              rewatching: rewatching,
            ),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
    );
  }
}
