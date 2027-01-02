import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../imdb/models.dart';
import '../../../imdb/providers.dart';
import '../../../player/models.dart';
import '../../../titles/airing.dart';
import '../../../titles/episodes.dart';
import '../../components/buttons.dart';
import '../../components/collection_actions.dart';
import '../../components/cards/card_parts.dart';
import '../../components/cards/episode_row.dart';
import '../../components/cards/episode_row_skeleton.dart';
import '../../components/chips.dart';
import '../../components/season_chips_loading.dart';
import '../../components/skeleton.dart';
import '../../components/download_button.dart';
import '../../components/elsewhere_control.dart';
import '../../components/remote/remote.dart';
import '../../components/title_link.dart';
import '../title/season_download_button.dart';
import '../../components/load_error.dart';
import '../../components/section_header.dart';
import '../../components/title_artwork.dart';
import '../../shared/play_route.dart';
import '../../shared/theme/theme.dart';
import '../../shared/title_format.dart';
import 'menu_rows.dart';
import 'panel_list.dart';
import 'player_layout.dart';
import 'side_panel.dart';
import 'queue_list.dart';

/// The title page's Episodes section, brought beside the picture: section
/// header, season chips and episode rows, on a floating panel. The playing
/// episode is marked and scrolled into view. A movie lists its collection the
/// same way, then what plays after it.
class EpisodesPanel extends ConsumerStatefulWidget {
  const EpisodesPanel({
    super.key,
    required this.queue,
    required this.onJump,
    required this.onClose,
    this.onBrowse,
    this.elsewhere,
  });

  final PlayQueue queue;
  final ValueChanged<int> onJump;
  final VoidCallback onClose;
  final VoidCallback? onBrowse;

  /// The device it plays on, when not this one. Only its own queue can be
  /// played from: anything else would start here.
  final String? elsewhere;

  @override
  ConsumerState<EpisodesPanel> createState() => _EpisodesPanelState();
}

class _EpisodesPanelState extends ConsumerState<EpisodesPanel> {
  final _currentKey = GlobalKey();
  late int? _season = widget.queue.current.season;
  bool _scrolled = false;

  PlaybackItem get _current => widget.queue.current;

  void _revealCurrent() {
    if (_scrolled) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _currentKey.currentContext;
      if (target == null) return;
      _scrolled = true;
      Scrollable.ensureVisible(target, alignment: 0.2);
    });
  }

  @override
  Widget build(BuildContext context) {
    final episodes = widget.queue.kind == QueueKind.episodes;
    final collection = widget.queue.collection;
    final series = _current.series;
    final details = series == null
        ? null
        : ref.watch(titleDetailsProvider(series.id));
    final seasonsLoading = details?.isLoading == true && !details!.hasValue;
    // Offline, the queue holds what can still be played.
    final seasons =
        details?.value?.seasons ??
        ({?_season, for (final i in widget.queue.items) ?i.season}.toList()
          ..sort());
    final season = _season;
    final state = series != null && season != null
        ? ref.watch(seasonEpisodesProvider((series.id, season)))
        : null;
    if (!episodes) _revealCurrent();
    final dense = context.playerLayout.handheld;
    final downloadable =
        episodes &&
        series != null &&
        season != null &&
        state?.items.any(
              (e) => airDate(e.releaseDate) != null && !isUpcoming(e),
            ) ==
            true;
    final close = SIconButton(
      icon: Icons.close_rounded,
      tooltip: 'Close (q)',
      onPressed: widget.onClose,
    );
    final bare = episodes && context.playerLayout.panelsSkipHeadings;
    final seasonRow = Row(
      children: [
        Expanded(
          child: seasonsLoading
              ? const SeasonChipsLoading()
              : SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: EdgeInsets.all(
                    context.focusStyle.lifts
                        ? context.focusStyle.reach
                        : dense
                        ? Space.s2
                        : Space.s4,
                  ),
                  child: Row(
                    spacing: dense ? Space.s4 : Space.s8,
                    children: [
                      for (final n in seasons)
                        SChip(
                          label: 'Season $n',
                          selected: n == season,
                          onTap: () => setState(() => _season = n),
                        ),
                    ],
                  ),
                ),
        ),
        if (downloadable)
          SeasonDownloadButton(series: series, season: season, iconOnly: dense)
        else
          SizedBox.square(
            dimension: context.density.iconButton,
            child: seasonsLoading || state?.loading == true
                ? const Padding(
                    padding: EdgeInsets.all(Space.s8),
                    child: Skeleton(),
                  )
                : null,
          ),
        if (bare) close,
      ],
    );
    // Sized by the player's panel slot.
    return PlayerMenuSurface(
      padding: playerPanelPadding(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (bare)
            seasonRow
          else
            SectionHeader(
              icon: episodes || collection != null
                  ? Icons.video_library_outlined
                  : Icons.playlist_play_rounded,
              title: queueLabel(widget.queue.kind),
              subtitle: episodes
                  ? series!.title
                  : collection?.name ?? 'Keeps playing after this',
              subtitleLink: episodes && series != null
                  ? TitleLink(
                      title: series,
                      season: season,
                      beforeOpen: widget.onBrowse,
                      preview: widget.elsewhere == null,
                      child: Text(
                        series.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.type.bodySmall.copyWith(
                          color: context.colors.foregroundMuted,
                        ),
                      ),
                    )
                  : null,
              count: episodes
                  ? (state?.total == null
                        ? null
                        : '${state!.total} in S$season')
                  : collection != null
                  ? (dense ? null : '${collection.titles.length} movies')
                  : '${widget.queue.items.length - 1} queued',
              tile: !dense,
              // In one line with its actions on a phone.
              action: collection != null && dense
                  ? Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        CollectionActions(collection, iconOnly: true),
                        close,
                      ],
                    )
                  : close,
            ),
          if (episodes && !bare) ...[
            SizedBox(height: dense ? 0 : Space.s16),
            seasonRow,
          ],
          if (collection != null && !dense) ...[
            const SizedBox(height: Space.s16),
            Align(
              alignment: Alignment.centerRight,
              child: CollectionActions(collection),
            ),
          ],
          SizedBox(height: dense ? Space.s4 : Space.s12),
          Expanded(
            child: episodes && state != null
                ? _seasonList(series!, season!, state)
                : _queueList(),
          ),
        ],
      ),
    );
  }

  Widget _queueList({int? season}) => QueueList(
    queue: widget.queue,
    season: season,
    currentKey: _currentKey,
    onJump: widget.onJump,
    onBrowse: widget.onBrowse,
    elsewhere: widget.elsewhere != null,
  );

  Widget _seasonList(ImdbTitle series, int season, SeasonEpisodes state) {
    final notifier = ref.read(
      seasonEpisodesProvider((series.id, season)).notifier,
    );
    if (state.loading) {
      // Clipped rather than scrolled: rows only hold the panel's shape.
      return SingleChildScrollView(
        physics: const NeverScrollableScrollPhysics(),
        child: EpisodeListSkeleton(
          compact: true,
          dense: context.playerLayout.handheld,
          divided: true,
        ),
      );
    }
    if (state.items.isEmpty) {
      if (state.error != null) {
        final failure = LoadError(
          message: "Couldn't load season $season. Check your connection.",
          onRetry: notifier.retry,
        );
        if (!widget.queue.items.any((i) => i.season == season)) return failure;
        _revealCurrent();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: Space.s12,
          children: [
            failure,
            Expanded(child: _queueList(season: season)),
          ],
        );
      }
      return Text(
        'No episodes are listed for season $season yet.',
        style: context.type.bodySmall.copyWith(
          color: context.colors.foregroundSecondary,
        ),
      );
    }
    _revealCurrent();
    final elsewhere = widget.elsewhere;
    return PanelList(
      children: [
        if (elsewhere != null && !state.items.every(_playable))
          PlayerMenuNote(
            'Only episodes in the queue on $elsewhere can be played there.',
          ),
        for (final (i, e) in state.items.indexed) ...[
          if (i > 0) const Divider(),
          _episodeRow(series, season, e),
        ],
        if (state.hasMore)
          Padding(
            padding: const EdgeInsets.only(top: Space.s12),
            child: Center(
              child: SButton(
                label: 'Show more episodes',
                icon: Icons.expand_more_rounded,
                loading: state.loadingMore,
                onPressed: notifier.loadMore,
              ),
            ),
          ),
      ],
    );
  }

  int _indexOf(ImdbEpisode e) =>
      widget.queue.items.indexWhere((i) => i.id == e.title.id);

  /// Anywhere else, only what is queued there can be asked for.
  bool _playable(ImdbEpisode e) =>
      widget.elsewhere == null || isUpcoming(e) || _indexOf(e) >= 0;

  Widget _episodeRow(ImdbTitle series, int season, ImdbEpisode e) {
    final t = e.title;
    final current = t.id == _current.id;
    final aired = e.releaseDate?.dateTime;
    final upcoming = isUpcoming(e);
    final code = episodeCode(e.seasonNumber ?? season, e.episodeNumber);
    final inQueue = _indexOf(e), here = widget.elsewhere == null;
    final VoidCallback? play = current || upcoming || !_playable(e)
        ? null
        : () =>
              inQueue >= 0 &&
                  !(here && onlyElsewhere(ref, widget.queue.items[inQueue]))
              ? widget.onJump(inQueue)
              : ref.playEpisode(series, e, season: season);
    final still = t.poster != null
        ? TitleArtwork(image: t.poster)
        : TitleBackdrop(title: series);
    return Consumer(
      builder: (context, ref, _) => InitialFocus(
        enabled: current,
        child: EpisodeRow(
          key: current ? _currentKey : null,
          compact: true,
          dense: context.playerLayout.handheld,
          selected: current,
          code: code,
          name: t.title,
          nameLink: TitleLink(
            title: series,
            episode: e,
            season: season,
            beforeOpen: widget.onBrowse,
            // Its preview plays here.
            preview: here,
            child: CardTitle(t.title, large: true),
          ),
          trailing: upcoming
              ? null
              : DownloadButton(
                  item: PlaybackItem.episode(series, e, season: season),
                ),
          meta: [
            if (aired != null)
              MetaItem(
                upcoming ? 'Airs ${dateLabel(aired)}' : dateLabel(aired),
                icon: Icons.event_outlined,
              ),
            if (t.rating != null)
              MetaItem(
                t.rating!.toStringAsFixed(1),
                icon: Icons.star_rounded,
                technical: true,
              ),
            ?elsewhereFact(ref, t.id),
          ],
          plot: t.plot,
          duration: t.runtimeSeconds == null
              ? null
              : stampLabel(Duration(seconds: t.runtimeSeconds!)),
          artwork: still,
          semanticLabel: current
              ? 'Now playing: $code, ${t.title}'
              : 'Play $code, ${t.title}',
          onTap: playFromPanel(context, play, current: current),
        ),
      ),
    );
  }
}
