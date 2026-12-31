import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../imdb/models.dart';
import '../../../lists/completed_episodes.dart';
import '../../../titles/airing.dart';
import '../../../titles/episodes.dart';
import '../../components/chips.dart';
import '../../components/section_header.dart';
import '../../components/selection/selection.dart';
import '../../shared/theme/theme.dart';
import '../../shared/title_format.dart';
import 'episode_list.dart';
import 'not_listed.dart';
import 'season_actions.dart';
import 'season_episode_row.dart';
import 'title_selection.dart';

/// A series' episodes, one season at a time: season chips, then the
/// season's episodes in air order, paged on request.
class TitleEpisodes extends ConsumerStatefulWidget {
  const TitleEpisodes({
    super.key,
    required this.series,
    required this.seasons,
    this.initialSeason,
    this.episodeId,
  });

  final ImdbTitle series;

  /// The first is shown when nothing else decides.
  final List<int> seasons;

  /// The season shown first; a later one shows it until the viewer picks a
  /// season themselves, since where they are in a series can arrive late.
  final int? initialSeason;

  /// The episode a link leads to, looked for until the viewer picks a
  /// season.
  final String? episodeId;

  @override
  ConsumerState<TitleEpisodes> createState() => _TitleEpisodesState();
}

class _TitleEpisodesState extends ConsumerState<TitleEpisodes>
    with AutomaticKeepAliveClientMixin {
  late int _season = _initial;
  bool _picked = false;

  // The linked episode turned out to be in another season.
  bool _moved = false;

  // The season stays as the viewer left it while the page scrolls away.
  @override
  bool get wantKeepAlive => _picked;

  int get _initial => widget.seasons.contains(widget.initialSeason)
      ? widget.initialSeason!
      : widget.seasons.first;

  @override
  void initState() {
    super.initState();
    _revalidate();
  }

  @override
  void didUpdateWidget(TitleEpisodes old) {
    super.didUpdateWidget(old);
    if (widget.episodeId != old.episodeId ||
        (!_picked && !_moved && widget.initialSeason != old.initialSeason)) {
      _season = _initial;
      _moved = false;
      _revalidate();
    }
  }

  /// A season kept from an earlier visit may have gained episodes since.
  void _revalidate() => _afterBuild(
    () => ref
        .read(seasonEpisodesProvider((widget.series.id, _season)).notifier)
        .revalidate(),
  );

  void _afterBuild(VoidCallback action) =>
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) action();
      });

  void _pick(int season) {
    setState(() {
      _season = season;
      _picked = true;
    });
    updateKeepAlive();
    _revalidate();
  }

  /// Looks for the linked episode: through the season's pages, then
  /// wherever IMDb lists it now. True once it is nowhere on this page.
  bool _seek(SeasonEpisodes episodes) {
    final id = widget.episodeId;
    if (_picked || id == null || episodes.items.any((e) => e.title.id == id)) {
      return false;
    }
    final unlisted =
        !_moved &&
        widget.initialSeason != null &&
        !widget.seasons.contains(widget.initialSeason);
    if (!unlisted) {
      if (episodes.loading || episodes.loadingMore || episodes.error != null) {
        return false;
      }
      if (episodes.hasMore) {
        final notifier = ref.read(
          seasonEpisodesProvider((widget.series.id, _season)).notifier,
        );
        _afterBuild(() {
          if (!_picked) notifier.loadMore();
        });
        return false;
      }
    }
    final listed = ref.watch(episodeSeasonProvider(id));
    if (listed.isLoading && !listed.hasError) return false;
    final season = listed.value;
    if (_moved || season == _season || !widget.seasons.contains(season)) {
      return true;
    }
    _afterBuild(() {
      if (_picked) return;
      setState(() {
        _season = season!;
        _moved = true;
      });
    });
    return false;
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final key = (widget.series.id, _season);
    final episodes = ref.watch(seasonEpisodesProvider(key));
    final total = episodes.total;
    final missing = _seek(episodes);
    final aired = [
      for (final e in airedEpisodesOf(
        episodes.items,
        all: allAired(widget.series),
      ))
        if ((e.episodeNumber ?? 0) > 0) episodeRef(e, _season),
    ];
    final name = seasonLabel(_season);
    final numbered = widget.seasons.where((n) => n > 0).length;
    final ungrouped = _ungrouped(episodes, aired.isNotEmpty);
    final choices = episodeChoices(widget.series, _season, episodes.items);
    return SelectionSource(
      group: key,
      ids: [for (final item in choices) item.id],
      actions: (ref, ids) => episodeSelectionActions(
        ref,
        widget.series,
        choices,
        ids,
        preview: (id) =>
            switch (episodes.items.where((e) => e.title.id == id).firstOrNull) {
              final e? => (_) => SeasonEpisodeCard(
                series: widget.series,
                season: _season,
                episode: e,
              ),
              null => null,
            },
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(
            icon: Icons.video_library_outlined,
            title: 'Episodes',
            subtitle: widget.seasons.length == 1
                ? name
                : [
                    numbered == 1 ? '1 season' : '$numbered seasons',
                    if (numbered < widget.seasons.length) 'specials',
                  ].join(' and '),
            count: total == null ? null : '$total in ${name.toLowerCase()}',
          ),
          const SizedBox(height: Space.s16),
          // The season's download sits at the end of its chips, beside
          // the column of episode downloads below.
          Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  // Room for the chips' outset focus rings.
                  padding: const EdgeInsets.all(Space.s4),
                  child: Row(
                    spacing: Space.s8,
                    children: [
                      for (final n in widget.seasons)
                        SChip(
                          label: seasonLabel(n),
                          selected: n == _season,
                          onTap: () => _pick(n),
                        ),
                    ],
                  ),
                ),
              ),
              if (episodes.loading ||
                  aired.isNotEmpty ||
                  choices.isNotEmpty) ...[
                const SizedBox(width: Space.s8),
                // Lines up with the episode rows' download buttons.
                Padding(
                  padding: const EdgeInsets.only(right: Space.s12),
                  child: SeasonActions(
                    series: widget.series,
                    season: _season,
                    aired: aired,
                    loading: episodes.loading,
                  ),
                ),
              ],
            ],
          ),
          if (missing) NotListed(_missing),
          if (ungrouped != null) _Note(ungrouped),
          const SizedBox(height: Space.s12),
          EpisodeList(
            series: widget.series,
            season: _season,
            state: episodes,
            episodeId: _picked ? null : widget.episodeId,
          ),
        ],
      ),
    );
  }

  String get _missing => switch (widget.initialSeason) {
    final linked? when !widget.seasons.contains(linked) =>
      'Season $linked isn’t listed yet, so its episode can’t be shown.',
    _ => 'That episode isn’t listed in season $_season.',
  };

  /// Why the season as a whole cannot be marked or downloaded, unless it
  /// simply has not aired, as its rows say.
  String? _ungrouped(SeasonEpisodes episodes, bool anyAired) {
    if (anyAired || episodes.items.isEmpty || episodes.hasMore) {
      return null;
    }
    if (episodes.items.every((e) => (e.episodeNumber ?? 0) <= 0)) {
      return "IMDb doesn't number these episodes, so they can't be marked or "
          'downloaded together.';
    }
    return episodes.items.any(isUpcoming)
        ? null
        : "IMDb doesn't date these episodes, so it isn't known which are "
              'out. Select the ones to mark or download together.';
  }
}

class _Note extends StatelessWidget {
  const _Note(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: Space.s8, left: Space.s4),
    child: Text(
      text,
      style: context.type.bodySmall.copyWith(
        color: context.colors.foregroundSecondary,
      ),
    ),
  );
}
