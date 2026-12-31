import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../following/tracked.dart';
import '../../../home/series_updates.dart';
import '../../../imdb/models.dart';
import '../../../player/models.dart';
import '../../components/buttons.dart';
import '../../components/cards/card_parts.dart';
import '../../components/cards/episode_card.dart';
import '../../components/cards/episode_card_skeleton.dart';
import '../../components/cards/title_preview.dart';
import '../../components/title_artwork.dart';
import '../../components/title_link.dart';
import '../../shared/play_route.dart';
import '../../shared/title_format.dart';
import '../../shared/title_route.dart';
import 'async_shelf.dart';
import 'home_layout.dart';
import 'tv/billboard_info.dart';

/// What came out in the viewer's series, each card playing the first
/// episode they have not seen.
class NewEpisodesShelf extends ConsumerWidget {
  const NewEpisodesShelf({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(newsSeriesProvider).isEmpty) return const SizedBox.shrink();
    final failed = ref.watch(releaseCheckProvider.select((c) => c.failed));
    final tv = HomeLayout.of(context).tv;
    return AsyncShelf<NewRelease>(
      icon: Icons.new_releases_outlined,
      title: 'New in your series',
      loadingCardBuilder: tv ? null : (_) => const EpisodeCardSkeleton(),
      subtitle: failed.isEmpty
          ? (tv ? null : 'New episodes and returning seasons')
          : 'Couldn’t check ${failedSeriesLabel(failed)}',
      count: (n) => '$n new',
      items: ref.watch(newReleasesProvider),
      spec: HomeLayout.of(context).episode,
      onRetry: ref.retryReleases,
      idOf: (r) => r.update.series.id,
      infoOf: (r, _) => r.newSeason
          ? BillboardInfo.title(
              r.update.series,
              lead: MetaItem(
                'Season ${r.update.season} is here',
                icon: Icons.new_releases_outlined,
              ),
            )
          : BillboardInfo.item(
              PlaybackItem.episode(
                r.update.series,
                r.next.episode,
                season: r.next.number.season,
              ),
              facts: [
                MetaItem(
                  'Aired ${relativeDay(r.next.aired)}',
                  icon: Icons.event_outlined,
                ),
              ],
            ),
      action: failed.isEmpty
          ? null
          : SButton.ghost(label: 'Retry', onPressed: ref.retryReleases),
      cardBuilder: (context, r, _) =>
          r.newSeason ? _SeasonCard(r) : _EpisodeCard(r),
    );
  }
}

class _SeasonCard extends ConsumerWidget {
  const _SeasonCard(this.release);
  final NewRelease release;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final u = release.update;
    void play() =>
        ref.playEpisode(u.series, release.next.episode, season: u.season);
    return EpisodeCard(
      showPlot: !HomeLayout.of(context).tv,
      series: u.series.title,
      seriesLink: TitleLink(
        title: u.series,
        season: u.season,
        child: CardEyebrow(u.series.title),
      ),
      code: 'New season',
      name: 'Season ${u.season}',
      nameLink: TitleLink(
        title: u.series,
        season: u.season,
        section: TitleSection.episodes,
        child: CardTitle('Season ${u.season}', large: true),
      ),
      meta: [
        MetaItem(
          'Premiered ${relativeDay(release.next.aired)}',
          icon: Icons.event_outlined,
        ),
      ],
      artwork: TitleBackdrop(title: u.series),
      onTap: play,
      preview: (_) => TitlePreview(
        title: u.series,
        onOpen: () => ref.openTitle(
          u.series,
          season: u.season,
          section: TitleSection.episodes,
        ),
        onPlay: play,
        playLabel: 'Play season ${u.season}',
      ),
    );
  }
}

class _EpisodeCard extends ConsumerWidget {
  const _EpisodeCard(this.release);
  final NewRelease release;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final series = release.update.series;
    final (number, episode) = (release.next.number, release.next.episode);
    final e = episode.title;
    final still = e.poster != null
        ? TitleArtwork(image: e.poster)
        : TitleBackdrop(title: series);
    void play() => ref.playEpisode(series, episode, season: number.season);
    return EpisodeCard(
      showPlot: !HomeLayout.of(context).tv,
      series: series.title,
      seriesLink: TitleLink(
        title: series,
        season: number.season,
        child: CardEyebrow(series.title),
      ),
      code: episodeCode(number.season, number.episode),
      name: e.title,
      nameLink: TitleLink(
        title: series,
        episode: episode,
        season: number.season,
        child: CardTitle(e.title, large: true),
      ),
      meta: [
        MetaItem(
          'Aired ${relativeDay(release.next.aired)}',
          icon: Icons.event_outlined,
        ),
        if (release.episodes.length > 1)
          MetaItem('${release.episodes.length} to watch')
        else if (e.rating != null)
          MetaItem(
            e.rating!.toStringAsFixed(1),
            icon: Icons.star_rounded,
            technical: true,
          ),
      ],
      duration: e.runtimeSeconds == null
          ? null
          : stampLabel(Duration(seconds: e.runtimeSeconds!)),
      plot: e.plot,
      isNew: DateTime.now().difference(release.update.aired).inDays < 7,
      artwork: still,
      onTap: play,
      preview: (_) => EpisodePreview(
        series: series,
        episode: episode,
        artwork: still,
        onOpen: () =>
            ref.openTitle(series, season: number.season, episodeId: e.id),
        onOpenSeries: () => ref.openTitle(series, season: number.season),
        onPlay: play,
      ),
    );
  }
}

/// "Severance" or "3 series".
String failedSeriesLabel(Map<String, ImdbTitle> failed) =>
    failed.length == 1 ? failed.values.single.title : '${failed.length} series';

extension RetryReleases on WidgetRef {
  /// Checks the series that failed again; the others keep their answers.
  void retryReleases() {
    for (final id in read(releaseCheckProvider).failed.keys) {
      invalidate(seriesUpdateProvider(id));
    }
  }
}
