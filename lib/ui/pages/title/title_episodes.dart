import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../imdb/models.dart';
import '../../../titles/episodes.dart';
import '../../components/chips.dart';
import '../../components/section_header.dart';
import '../../components/selection/selection.dart';
import '../../components/selection/selection_item.dart';
import '../../components/skeleton.dart';
import '../../shared/theme/theme.dart';
import 'season_download_button.dart';
import 'season_watched_button.dart';
import 'episode_list.dart';
import 'not_listed.dart';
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
  final List<int> seasons;

  /// The season shown first; a later one shows it until the viewer picks a
  /// season themselves, since where they are in a series can arrive late.
  final int? initialSeason;
  final String? episodeId;

  @override
  ConsumerState<TitleEpisodes> createState() => _TitleEpisodesState();
}

class _TitleEpisodesState extends ConsumerState<TitleEpisodes> {
  late int _season = _initial;
  bool _picked = false;

  int get _initial => widget.seasons.contains(widget.initialSeason)
      ? widget.initialSeason!
      : widget.seasons.first;

  @override
  void didUpdateWidget(TitleEpisodes old) {
    super.didUpdateWidget(old);
    if (widget.episodeId != old.episodeId ||
        (!_picked && widget.initialSeason != old.initialSeason)) {
      _season = _initial;
    }
  }

  /// What to say when a link named an episode that is not in the list.
  String? _missing(SeasonEpisodes episodes) {
    if (_picked || widget.episodeId == null) return null;
    final linked = widget.initialSeason;
    if (linked != null && !widget.seasons.contains(linked)) {
      return 'Season $linked isn’t listed yet, so its episode can’t be shown.';
    }
    final settled =
        !episodes.loading &&
        !episodes.loadingMore &&
        !episodes.hasMore &&
        episodes.error == null;
    return settled && !episodes.items.any((e) => e.title.id == widget.episodeId)
        ? 'That episode isn’t listed in season $_season.'
        : null;
  }

  @override
  Widget build(BuildContext context) {
    final key = (widget.series.id, _season);
    final episodes = ref.watch(seasonEpisodesProvider(key));
    final total = episodes.total;
    // A deep link can point beyond the first provider page. Keep loading
    // until found, exhausted, or failed; the provider guards duplicate loads.
    if (!_picked &&
        widget.episodeId != null &&
        !episodes.items.any((e) => e.title.id == widget.episodeId) &&
        episodes.hasMore &&
        !episodes.loadingMore &&
        episodes.error == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_picked) {
          ref.read(seasonEpisodesProvider(key).notifier).loadMore();
        }
      });
    }
    final today = DateTime.now();
    final lastAired = episodes.items
        .where((e) => e.releaseDate?.dateTime?.isAfter(today) == false)
        .map((e) => e.episodeNumber ?? 0)
        .fold(0, (a, b) => a > b ? a : b);
    final download = lastAired > 0
        ? Row(
            mainAxisSize: MainAxisSize.min,
            spacing: Space.s4,
            children: [
              const SelectButton(),
              SeasonWatchedButton(
                series: widget.series,
                season: _season,
                lastAired: lastAired,
              ),
              SeasonDownloadButton(series: widget.series, season: _season),
            ],
          )
        : SizedBox(
            width: context.density.iconButton * 3 + Space.s4 * 2,
            height: context.density.iconButton,
            child: episodes.loading
                ? const Padding(
                    padding: EdgeInsets.all(Space.s8),
                    child: Skeleton(radius: Radii.control),
                  )
                : null,
          );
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
              final e? => (_) => episodeCard(ref, widget.series, e, _season),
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
                ? 'Season $_season'
                : '${widget.seasons.length} seasons',
            count: total == null ? null : '$total in season $_season',
          ),
          ...[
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
                            label: 'Season $n',
                            selected: n == _season,
                            onTap: () => setState(() {
                              _season = n;
                              _picked = true;
                            }),
                          ),
                      ],
                    ),
                  ),
                ),
                ...[
                  const SizedBox(width: Space.s8),
                  // Lines up with the episode rows' download buttons.
                  Padding(
                    padding: const EdgeInsets.only(right: Space.s12),
                    child: download,
                  ),
                ],
              ],
            ),
          ],
          const SizedBox(height: Space.s12),
          if (_missing(episodes) case final missing?) NotListed(missing),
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
}
