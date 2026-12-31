import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../collections/next.dart';
import '../../../home/catalog_rows.dart';
import '../../../home/downloaded.dart';
import '../../../home/more_like.dart';
import '../../../home/series_updates.dart';
import '../../../shared/app_lifecycle.dart';
import '../../../titles/pick_up.dart';
import '../../../shared/net/online.dart';
import '../../../lists/models.dart';
import '../../components/motion.dart';
import '../../components/hover_preview.dart';
import 'downloaded_shelf.dart';
import 'list_shelf.dart';
import 'featured_section.dart';
import '../../shared/layout/adaptive.dart';
import 'home_layout.dart';
import 'home_section.dart';
import 'continue_shelf.dart';
import 'continuity_card.dart';
import 'home_shelves.dart';
import 'new_episodes_shelf.dart';
import 'offline_spotlight.dart';
import 'spotlight_ambient.dart';
import 'tv/billboard_actions.dart';
import 'tv/billboard_info.dart';
import 'tv/tv_home.dart';

/// Streaming-style landing: a trending spotlight, personal rows (resume,
/// new releases, more like something watched), then IMDb
/// catalog rows. Offline, the page keeps to what plays without a connection,
/// led by a spotlight of downloads, and everything returns once back online.
class HomePage extends ConsumerStatefulWidget {
  const HomePage({super.key});

  @override
  ConsumerState<HomePage> createState() => _HomePageState();
}

class _HomePageState extends ConsumerState<HomePage> {
  final _scroll = ScrollController();
  int? _previewSection;

  /// The section a remote is in; those above may change without moving it.
  int _focusedSection = 0;

  /// Rows older than this load again when the app is returned to, or while
  /// it stays open; they stay on screen meanwhile.
  static const _stale = Duration(hours: 3);
  DateTime _loaded = DateTime.now();
  late final Timer _freshness;

  @override
  void initState() {
    super.initState();
    _freshness = Timer.periodic(
      const Duration(minutes: 15),
      (_) => _reloadStale(),
    );
  }

  void _reloadStale() {
    if (DateTime.now().difference(_loaded) < _stale) return;
    if (ref.read(onlineProvider)) _reload();
  }

  @override
  void dispose() {
    _freshness.cancel();
    _scroll.dispose();
    super.dispose();
  }

  static const _sections = <Widget>[
    FeaturedSection(),
    ContinuityCard(),
    ContinueWatchingShelf(),
    NewEpisodesShelf(),
    ListShelf(WatchStatus.planned),
    CatalogShelf(CatalogRow.trending),
    MoreLikeShelf(),
    ..._catalog,
  ];

  /// Offline, only what plays: downloads lead, then what can be resumed
  /// from this device or a paired one nearby.
  static const _offlineSections = <Widget>[
    OfflineHead(),
    ContinuityCard(),
    ContinueWatchingShelf(),
    DownloadedShelf(),
    NearbyShelf(),
  ];

  static const _catalog = <Widget>[
    CatalogShelf(CatalogRow.newReleases),
    CatalogShelf(CatalogRow.popularSeries),
    CatalogShelf(CatalogRow.popularMovies),
    CatalogShelf(CatalogRow.topRated),
    CatalogShelf(CatalogRow.action),
    CatalogShelf(CatalogRow.comedy),
    CatalogShelf(CatalogRow.sciFi),
    CatalogShelf(CatalogRow.animation),
    CatalogShelf(CatalogRow.horror),
  ];

  Future<void> _refresh() async {
    // Offline, pulling checks the connection; coming back reloads.
    if (!ref.read(onlineProvider)) {
      return ref.read(onlineProvider.notifier).check();
    }
    ref.read(catalogRenewalProvider).addAll(CatalogRow.values);
    ref.invalidate(moreLikeSeedProvider);
    _reload();
    // Each row shows its own failure; the spinner only waits.
    await Future.wait([
      for (final row in CatalogRow.values)
        ref.read(catalogRowProvider(row).future).then((_) {}, onError: (_) {}),
      ref.read(moreLikeProvider.future).then((_) {}, onError: (_) {}),
    ]);
  }

  void _reload() {
    _loaded = DateTime.now();
    for (final row in CatalogRow.values) {
      ref.invalidate(catalogRowProvider(row));
    }
    ref
      ..invalidate(pickUpProvider)
      ..invalidate(nextInCollectionsProvider)
      ..invalidate(moreLikeProvider)
      ..invalidate(seriesUpdateProvider);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(onlineProvider, (wasOnline, online) {
      if (wasOnline == false && online) _reload();
    });
    ref.listen(AppLifecycleNotifier.provider, (_, state) {
      if (state == AppLifecycleState.resumed) _reloadStale();
    });
    final online = ref.watch(onlineProvider);
    final tv = context.input == InputMode.remote;
    return LayoutBuilder(
      builder: (context, box) => HomeLayout(
        layout: LayoutSize(box.biggest),
        textScaler: MediaQuery.textScalerOf(context),
        tv: tv,
        child: tv
            ? TvHome(
                rows: RevealMemory(child: Builder(builder: _list)),
              )
            : Stack(
                children: [
                  // The wash follows whichever spotlight leads the page.
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    height: (box.maxWidth * 0.7).clamp(560, 1000),
                    child: SpotlightAmbient(
                      scroll: _scroll,
                      titles: online
                          ? ref.watch(featuredTitlesProvider).value ?? const []
                          : [
                              for (final p in ref.watch(
                                offlineSpotlightProvider,
                              ))
                                p.show,
                            ],
                    ),
                  ),
                  RefreshIndicator(
                    onRefresh: _refresh,
                    child: RevealMemory(child: Builder(builder: _list)),
                  ),
                ],
              ),
      ),
    );
  }

  Widget _tvSection(int i, Widget section) => Focus(
    canRequestFocus: false,
    skipTraversal: true,
    includeSemantics: false,
    onFocusChange: (focused) {
      if (!focused) return;
      setState(() => _focusedSection = i);
      // Neither the actions nor a handoff has a tile to describe.
      if (i < 2) ref.read(browsedProvider.notifier).clear();
    },
    child: section,
  );

  Widget _list(BuildContext context) {
    final layout = HomeLayout.of(context);
    final gutter = layout.gutter;
    final tv = layout.tv;
    final sections = ref.watch(onlineProvider) ? _sections : _offlineSections;
    return CustomScrollView(
      controller: _scroll,
      // Pulling to refresh works however short the page is.
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        if (!tv) SliverPadding(padding: EdgeInsets.only(top: gutter)),
        // Separate slivers measure every preceding section exactly, even when
        // its shelf is empty, rather than estimating lazy-list child offsets.
        for (var i = 0; i < sections.length; i++)
          HomeSection(
            preserveFollowing:
                i < (_previewSection ?? 0) || (tv && i < _focusedSection),
            child: NotificationListener<HoverPreviewVisibility>(
              onNotification: (notice) {
                if (notice.visible) {
                  setState(() => _previewSection = i);
                } else {
                  // Menu actions can dismiss the preview before the list's
                  // new geometry is laid out. Retain its anchor for that frame.
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted && _previewSection == i) {
                      setState(() => _previewSection = null);
                    }
                  });
                }
                return true;
              },
              child: tv
                  ? _tvSection(
                      i,
                      i == 0 ? const BillboardActions() : sections[i],
                    )
                  : i == 0
                  ? Padding(
                      padding: layout.insets.horizontal,
                      child: sections[i],
                    )
                  : sections[i],
            ),
          ),
        SliverPadding(padding: EdgeInsets.only(bottom: gutter * 2)),
      ],
    );
  }
}
