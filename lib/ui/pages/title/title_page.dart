import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../collections/providers.dart';
import '../../../imdb/models.dart';
import '../../../imdb/providers.dart';
import '../../../library/models.dart';
import '../../../library/notifier.dart';
import '../../../player/models.dart';
import '../../../player/prefetch.dart';
import '../../../player/queue_builder.dart';
import '../../../titles/cast.dart';
import '../../../titles/pick_up.dart';
import '../../components/buttons.dart';
import '../../components/download_button.dart';
import '../../components/list_button.dart';
import '../../../shared/net/online.dart';
import '../../components/load_error.dart';
import '../../components/motion.dart';
import '../../components/pick_up_button.dart';
import '../../components/selection/selection_host.dart';
import '../../components/upcoming_button.dart';
import '../../shared/early_search.dart';
import '../../shared/theme/theme.dart';
import '../../shared/title_route.dart';
import '../../shared/play_route.dart';
import '../player/mini_clearance.dart';
import 'cast_column.dart';
import 'downloaded_episodes.dart';
import 'hero_stop.dart';
import 'not_listed.dart';
import 'reviews_shelf.dart';
import 'route_memory.dart';
import 'row_focus.dart';
import 'title_collection.dart';
import 'title_episodes.dart';
import 'title_episodes_loading.dart';
import 'title_hero.dart';
import 'title_shelves.dart';
import '../../shared/layout/adaptive.dart';

/// Everything about one title: a hero carrying its details, cast, episodes
/// for series, the rest of a movie's collection, related titles and reviews. Opens over the current
/// destination; Back, from the system or the shell's [BackGesture], and
/// the hero's Back button return to it, and a remote to what it opened.
class TitlePage extends ConsumerStatefulWidget {
  const TitlePage({super.key, required this.route});

  final TitleRoute route;

  @override
  ConsumerState<TitlePage> createState() => _TitlePageState();
}

class _TitlePageState extends ConsumerState<TitlePage> {
  final _episodesKey = GlobalKey();
  final _scroll = ScrollController();
  final _collectionKey = GlobalKey();
  final _memoryKey = GlobalKey<RouteMemoryState>();
  bool _landed = false;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  ImdbTitle get _title => widget.route.title;

  void _back() => ref.read(openRoutesProvider.notifier).back();

  void _showEpisodes() => unawaited(_show(_episodesKey));

  Future<void> _show(GlobalKey section) async {
    await _layOut(section);
    final target = section.currentContext;
    if (!mounted || target == null || !target.mounted) return;
    // A remote goes there, and the page follows.
    if (context.input == InputMode.remote) {
      focusSection(target);
      return;
    }
    await Scrollable.ensureVisible(
      target,
      duration: reduceMotion(context) ? Duration.zero : Motion.artwork,
      curve: Motion.change,
    );
  }

  /// Goes where the route points, once [section] is there to go to. A
  /// linked episode's own row then scrolls to itself.
  void _land(TitleSection section) {
    final route = widget.route;
    final episode = route.episodeId != null;
    final wanted = episode ? TitleSection.episodes : route.section;
    if (_landed || wanted != section) return;
    _landed = true;
    final key = switch (section) {
      TitleSection.episodes => _episodesKey,
      TitleSection.collection => _collectionKey,
    };
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      // With a remote, not over what the viewer left or has moved to.
      final memory = _memoryKey.currentState;
      if (memory != null && (memory.returning || memory.touched)) return;
      unawaited(episode ? _layOut(key) : _show(key));
    });
  }

  /// The page lays out sections lazily: scrolls until [section] is built.
  Future<void> _layOut(GlobalKey section) async {
    while (mounted && section.currentContext == null && _scroll.hasClients) {
      final position = _scroll.position;
      final next = (position.pixels + position.viewportDimension).clamp(
        0.0,
        position.maxScrollExtent,
      );
      if (next <= position.pixels) break;
      _scroll.jumpTo(next);
      await WidgetsBinding.instance.endOfFrame;
    }
  }

  @override
  Widget build(BuildContext context) => RouteMemory(
    key: _memoryKey,
    route: widget.route,
    scroll: _scroll,
    child: _page(context),
  );

  Widget _page(BuildContext context) {
    final details = ref.watch(titleDetailsProvider(_title.id));
    final online = ref.watch(onlineProvider);
    final d = details.value;
    final collection = _title.canHaveEpisodes == true
        ? null
        : ref.watch(movieCollectionProvider(_title.id)).value;
    final loading = d == null && details.isLoading;
    final title = d?.title ?? _title;
    // Specials come last: a series starts at its first season.
    final numbers = [...?d?.seasons]..sort();
    final seasons = [
      ...numbers.where((n) => n > 0),
      if (numbers.contains(0)) 0,
    ];
    // What is known offline: the episodes that are here.
    final downloaded = d == null && !loading && _title.canHaveEpisodes == true
        ? ref.watch(downloadedEpisodesProvider(_title.id))
        : const <PlaybackItem>[];
    final upcoming = ref.awaitsTitle(title, released: d?.releaseDate);
    final pickUp = ref.watch(pickUpProvider(_title.id));
    final pick = ref.watch(pickUpPresentationProvider(_title.id));
    if (!pickUp.isLoading &&
        !pickUp.hasError &&
        pick?.caughtUp != true &&
        !upcoming) {
      final request = pick?.item == null
          ? PlayTitle(title)
          : requestFor(pick!.item!);
      ref.watch(mediaTorrentPrefetchProvider(PrefetchRequest(request)));
    }
    if (seasons.isNotEmpty || downloaded.isNotEmpty) {
      _land(TitleSection.episodes);
    }
    if (collection != null) _land(TitleSection.collection);
    return ColoredBox(
      color: context.colors.surface,
      // Rows scrolled away and back keep their settled tiles.
      child: SelectionHost(
        child: RevealMemory(
          child: LayoutBuilder(
            builder: (context, box) {
              final shelves = TitleShelfLayout(
                context,
                layout: LayoutSize(box.biggest),
              );
              final gutter = shelves.gutter;
              final cast = d == null ? null : ref.watch(castProvider(title.id));
              final hasCast = cast != null && cast.items.isNotEmpty;
              Widget padded(Widget child) =>
                  Padding(padding: shelves.insets.horizontal, child: child);
              // Large layouts keep the cast beside a series' episodes rather
              // than as a row above them.
              final castBeside =
                  shelves.layout.large && hasCast && seasons.isNotEmpty;
              final episodes = loading && _title.canHaveEpisodes == true
                  ? TitleEpisodesLoading(key: _episodesKey)
                  : downloaded.isNotEmpty
                  ? DownloadedEpisodes(
                      key: _episodesKey,
                      episodes: downloaded,
                      episodeId: widget.route.episodeId,
                    )
                  : seasons.isEmpty
                  ? null
                  : TitleEpisodes(
                      key: _episodesKey,
                      series: _title,
                      seasons: seasons,
                      initialSeason: widget.route.season ?? pick?.season,
                      episodeId: widget.route.episodeId,
                      nextEpisodeId: pick?.item?.id,
                    );
              final sections = <Widget>[
                padded(
                  HeroStop(
                    child: TitleHero(
                      title: title,
                      details: d,
                      onBack: _back,
                      playAction: upcoming
                          ? UpcomingButton(title, released: d?.releaseDate)
                          : PickUpButton(
                              titleId: _title.id,
                              onCaughtUp: _showEpisodes,
                              onPressed: () => ref.playOrPickUp(title),
                            ),
                      onEpisodes: seasons.isEmpty && downloaded.isEmpty
                          ? null
                          : _showEpisodes,
                      actions: [
                        if (upcoming && title.canHaveEpisodes != true)
                          SButton(
                            label: searchAnywayLabel,
                            icon: Icons.search_rounded,
                            onPressed: () => ref.searchTitleAnyway(
                              title,
                              released: d?.releaseDate,
                            ),
                          ),
                        ListButton(title: title),
                        // A series downloads by episode, from its episodes.
                        if (title.canHaveEpisodes != true &&
                            !upcoming &&
                            (d != null ||
                                title.canHaveEpisodes == false ||
                                ref.watch(offlineStateProvider(title.id))
                                    is! NotDownloaded))
                          DownloadButton(
                            item: PlaybackItem(title: title),
                            labelled: true,
                          ),
                      ],
                    ),
                  ),
                ),
                // Offline, the hero shows what is known; details return
                // with the connection.
                if (details.hasError && d == null && online)
                  padded(
                    LoadError(
                      message:
                          "Couldn't load this title's details. "
                          'Check your connection.',
                      onRetry: () =>
                          ref.invalidate(titleDetailsProvider(_title.id)),
                    ),
                  ),
                if (d != null &&
                    seasons.isEmpty &&
                    widget.route.episodeId != null)
                  padded(const NotListed('Its episodes aren’t listed yet.')),
                // Who is in it reads as part of the title's information, so
                // it follows the hero, ahead of the episode list.
                // Skeleton rows while details load, except where a large
                // series will put its cast beside the episodes instead.
                if (loading &&
                    !(shelves.layout.large && _title.canHaveEpisodes == true))
                  CastShelf(titleId: title.id, cast: null, layout: shelves)
                else if (hasCast && !castBeside)
                  CastShelf(titleId: title.id, cast: cast, layout: shelves),
                if (episodes != null)
                  padded(
                    castBeside
                        ? Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            spacing: Space.s32,
                            children: [
                              Expanded(child: episodes),
                              SizedBox(
                                width: CastColumn.width,
                                child: CastColumn(
                                  titleId: title.id,
                                  cast: cast,
                                ),
                              ),
                            ],
                          )
                        : episodes,
                  ),
                if (collection != null)
                  padded(
                    TitleCollection(
                      key: _collectionKey,
                      titleId: _title.id,
                      collection: collection,
                    ),
                  ),
                if (loading)
                  RecommendationsShelf(titles: null, layout: shelves)
                else if (d != null && d.recommendations.items.isNotEmpty)
                  RecommendationsShelf(
                    titles: d.recommendations.items,
                    layout: shelves,
                  ),
                ReviewsShelf(titleId: _title.id, layout: shelves),
              ];
              return ListView(
                controller: _scroll,
                padding: EdgeInsets.only(
                  top: gutter,
                  bottom: gutter * 2 + miniPlayerClearance(context, ref),
                ),
                children: [
                  // Shelves span the page; everything else is padded into
                  // the content column.
                  for (final (i, s) in sections.indexed)
                    Padding(
                      padding: EdgeInsets.only(top: i == 0 ? 0 : Space.s48),
                      child: s,
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
