import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../../collections/providers.dart';
import '../../../downloads/manager.dart';
import '../../../downloads/models.dart';
import '../../../following/auto_downloads.dart';
import '../../../imdb/models.dart';
import '../../../library/download_place.dart';
import '../../../library/download_review.dart';
import '../../../library/models.dart';
import '../../../library/notifier.dart';
import '../../../library/pending_downloads.dart';
import '../../../library/season_download.dart';
import '../../../player/models.dart';
import '../../../settings/notifier.dart';
import '../../../sync/elsewhere.dart';
import '../../../titles/episodes.dart';
import '../../components/buttons.dart';
import '../../components/navigation.dart';
import '../../components/selection/selection.dart';
import '../../components/selection/selection_host.dart';
import '../../components/selection/selection_item.dart';
import '../../shared/layout/adaptive.dart';
import '../../shared/open_folder.dart';
import '../../shared/selection_downloads.dart';
import '../../shared/theme/theme.dart';
import '../page_scaffold.dart';
import 'complete_tab.dart';
import 'download_groups.dart';
import 'downloads_tabs.dart';
import 'ongoing_tab.dart';
import 'smart_tab.dart';

export 'downloads_tabs.dart';

final _log = Logger('sentorr.downloads.page');

/// Everything downloaded or on its way, in tabs: Ongoing and Complete,
/// and Smart while smart downloads are on or hold anything. It opens on
/// Ongoing while anything is, otherwise where there is something to see.
class DownloadsPage extends ConsumerWidget {
  const DownloadsPage({super.key});

  /// Rows stop growing here so progress tracks and actions stay near the
  /// name on wide windows; the rest becomes margin.
  static const _listMax = 1040.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final entries = ref.watch(libraryProvider);
    final known = ref.watch(downloadsProvider);
    final downloads = {
      for (final d in known.value ?? <DownloadItem>[]) d.id: d,
    };
    final asked = ref.watch(pendingDownloadsProvider);
    final planning = ref
        .watch(planningProvider)
        .where((id) => !asked.containsKey(id))
        .length;
    final pending = asked.length + ref.watch(failedCopiesProvider).length;
    final seasons = _planningSeasons(ref);
    final reviews = ref.watch(autoDownloadReviewsProvider).length;
    final copying = ref.watch(copyingProvider);
    final views = <DownloadView>[
      for (final c in copying.values)
        (entry: c.entry, download: null, state: c.state),
      for (final e in entries)
        if (!copying.containsKey(e.id))
          (
            entry: e,
            download: downloads[e.downloadId],
            state: offlineStateOf(e, downloads[e.downloadId]),
          ),
    ];
    final smart = [
      for (final v in views)
        if (v.entry.origin == LibraryOrigin.smart) v,
    ];
    final ongoing = [
      for (final v in views)
        if (v.state is! Downloaded && v.entry.origin != LibraryOrigin.smart) v,
    ];
    final complete = [
      for (final v in views)
        if (v.state is Downloaded && v.entry.origin != LibraryOrigin.smart) v,
    ];
    // Counted over both tabs, so a movie stays in its collection as the
    // others finish.
    final collections = downloadCollections([
      ...ongoing,
      ...complete,
    ], ref.watch(collectionPlacesProvider));
    final showSmart =
        smart.isNotEmpty ||
        ref.watch(settingsProvider.select((s) => s.smart.enabled));
    // One that failed here still shows where it can be had from.
    final here = {
      for (final v in views)
        if (v.state is! DownloadFailed) v.entry.id,
      ...ref.watch(planningProvider),
    };
    final elsewhere = ref.watch(elsewhereProvider);
    // Each device's items not on this one, split as the tabs are.
    List<DeviceHoldings> held({required bool finished}) => [
      for (final d in elsewhere)
        (
          id: d.id,
          name: d.name,
          items: [
            for (final e in d.items)
              if (e.finished == finished && !here.contains(e.item.id)) e,
          ],
        ),
    ];
    final busy =
        ongoing.isNotEmpty ||
        planning > 0 ||
        pending > 0 ||
        seasons.isNotEmpty ||
        reviews > 0;
    final coming = held(finished: false), there = held(finished: true);
    final comingCount = _count(coming), thereCount = _count(there);
    final best = busy
        ? DownloadsTab.ongoing
        : complete.isNotEmpty
        ? DownloadsTab.complete
        : smart.isNotEmpty
        ? DownloadsTab.smart
        : thereCount > 0 && comingCount == 0
        ? DownloadsTab.complete
        : DownloadsTab.ongoing;
    final picked = ref.watch(downloadsTabProvider);
    final reveal = ref.watch(readyDownloadsRevealProvider);
    final target = reveal == null
        ? null
        : _tabOf(
            reveal.place,
            ongoing: ongoing,
            complete: complete,
            smart: smart,
            pending: [
              for (final p in asked.values) p.item,
              for (final f in ref.read(failedCopiesProvider).values)
                f.entry.item,
            ],
            seasons: seasons.keys,
            coming: coming,
            there: there,
          );
    if (reveal != null && target == null) {
      _log.info('A link named a download that is no longer here');
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) {
          ref.read(downloadsRevealProvider.notifier).take(reveal);
        }
      });
    }
    final tab = target != null
        ? ref.read(downloadsTabProvider.notifier).land(target)
        : picked != null && (picked != DownloadsTab.smart || showSmart)
        ? picked
        : ref
              .read(downloadsTabProvider.notifier)
              .open(
                best,
                known:
                    known.hasValue &&
                    (busy || views.isNotEmpty || comingCount + thereCount > 0),
              );
    // One on its way out is past choosing for.
    final leaving = ref.watch(pendingRemovalsProvider);
    final selectable = [
      for (final id in switch (tab) {
        DownloadsTab.ongoing => shownOrder(ongoing, collections),
        DownloadsTab.complete => shownOrder(
          complete,
          collections,
          bySeries: true,
        ),
        DownloadsTab.smart => shownOrder(smart, const {}),
      })
        if (!leaving.containsKey(id)) id,
    ];
    final page = LayoutBuilder(
      builder: (context, box) {
        final compact = LayoutSize(box.biggest).compact;
        return PageScaffold(
          maxWidth: _listMax,
          children: [
            Row(
              children: [
                Expanded(
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    // Three tabs outgrow a phone beside the buttons.
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: SegmentedTabs(
                        value: tab,
                        segments: {
                          DownloadsTab.ongoing: _label(
                            'Ongoing',
                            ongoing.length + reviews + pending + comingCount,
                          ),
                          DownloadsTab.complete: _label(
                            'Complete',
                            complete.length + thereCount,
                          ),
                          if (showSmart)
                            DownloadsTab.smart: _label('Smart', smart.length),
                        },
                        onChanged: ref.read(downloadsTabProvider.notifier).pick,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: Space.s8),
                SelectButton(labelled: !compact),
                if (tab == DownloadsTab.complete && complete.isNotEmpty)
                  compact
                      ? SIconButton(
                          icon: Icons.folder_open_rounded,
                          tooltip: 'Open folder',
                          onPressed: () => _openFolder(ref),
                        )
                      : SButton.ghost(
                          label: 'Open folder',
                          icon: Icons.folder_open_rounded,
                          onPressed: () => _openFolder(ref),
                        ),
              ],
            ),
            const SizedBox(height: Space.s24),
            switch (tab) {
              DownloadsTab.ongoing => OngoingTab(
                views: ongoing,
                collections: collections,
                planning: planning,
                pending: pending,
                seasons: seasons,
                elsewhere: coming,
                compact: compact,
              ),
              DownloadsTab.complete => CompleteTab(
                views: complete,
                collections: collections,
                elsewhere: there,
                compact: compact,
              ),
              DownloadsTab.smart => SmartTab(views: smart, compact: compact),
            },
          ],
        );
      },
    );
    return SelectionHost(
      child: SelectionSource(
        group: tab,
        ids: selectable,
        actions: downloadSelectionActions,
        child: page,
      ),
    );
  }

  /// Where [place] is now: on its way before finished, this device before
  /// others. Null when nothing here is it.
  static DownloadsTab? _tabOf(
    DownloadPlace place, {
    required List<DownloadView> ongoing,
    required List<DownloadView> complete,
    required List<DownloadView> smart,
    required List<PlaybackItem> pending,
    required Iterable<SeasonKey> seasons,
    required List<DeviceHoldings> coming,
    required List<DeviceHoldings> there,
  }) {
    bool at(DownloadView v) => place.covers(v.entry.item);
    bool held(List<DeviceHoldings> devices) =>
        devices.any((d) => d.items.any((e) => place.covers(e.item)));
    if (ongoing.any((v) => at(v) && v.state is! DownloadFailed) ||
        pending.any(place.covers) ||
        (place is DownloadedSeason &&
            seasons.contains((place.seriesId, place.season)))) {
      return DownloadsTab.ongoing;
    }
    if (complete.any(at)) return DownloadsTab.complete;
    if (smart.any(at)) return DownloadsTab.smart;
    if (ongoing.any(at) || held(coming)) return DownloadsTab.ongoing;
    return held(there) ? DownloadsTab.complete : null;
  }

  static int _count(List<DeviceHoldings> devices) =>
      devices.fold(0, (n, d) => n + d.items.length);

  static String _label(String name, int count) =>
      count == 0 ? name : '$name  $count';

  static void _openFolder(WidgetRef ref) =>
      openFolder(ref.read(downloadsDirectoryProvider));

  /// Seasons whose torrents are being found or queued, with their series.
  static Map<SeasonKey, ImdbTitle> _planningSeasons(WidgetRef ref) {
    final queueing = ref.watch(seasonDownloadsProvider);
    final seasons = ref.read(seasonDownloadsProvider.notifier);
    return {
      for (final r in ref.watch(downloadReviewsProvider))
        if (r.isSeason) (r.series!.id, r.season!): r.series!,
      for (final key in queueing) key: ?seasons.seriesFor(key),
    };
  }
}
