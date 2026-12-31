import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../imdb/models.dart';
import '../../../titles/person.dart';
import '../../components/adaptive_sheet.dart';
import '../../components/buttons.dart';
import '../../components/dialog_actions.dart';
import '../../components/interactive.dart';
import '../../components/load_error.dart';
import '../../components/remote/remote.dart';
import '../../components/skeleton.dart';
import '../../shared/theme/theme.dart';
import '../../shared/title_format.dart';
import '../../shared/title_route.dart';

/// The episodes behind a series credit; choosing one opens the series at
/// it.
Future<void> showCreditedEpisodes(
  BuildContext context, {
  required String personId,
  required ImdbTitle series,
  required Set<String> categories,
}) => showAdaptiveSheet<void>(
  context,
  builder: (context) => _CreditedEpisodes(
    series: series,
    request: (
      personId: personId,
      seriesId: series.id,
      categories: categories.join(','),
    ),
  ),
);

class _CreditedEpisodes extends ConsumerWidget {
  const _CreditedEpisodes({required this.series, required this.request});

  final ImdbTitle series;
  final CreditedEpisodesKey request;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final provider = creditedEpisodesProvider(request);
    final async = ref.watch(provider);
    final page = async.value;
    final note = context.type.bodySmall.copyWith(color: c.foregroundSecondary);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Episodes of ${series.title}',
          style: context.type.title.copyWith(color: c.foreground),
        ),
        if (page != null && (page.total ?? 0) > page.items.length) ...[
          const SizedBox(height: Space.s4),
          Text('The latest ${page.items.length} of ${page.total}', style: note),
        ],
        const SizedBox(height: Space.s16),
        Flexible(
          child: async.isLoading
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  spacing: Space.s12,
                  children: [
                    for (var i = 0; i < 4; i++)
                      Skeleton.text(style: context.type.body),
                  ],
                )
              : page == null
              ? LoadError(
                  message: "Couldn't load these episodes.",
                  onRetry: () => ref.invalidate(provider),
                )
              : page.items.isEmpty
              ? Text('IMDb does not say which episodes.', style: note)
              : FocusGroup.column(
                  itemCount: page.items.length,
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: page.items.length,
                    itemBuilder: (context, i) => FocusItem(
                      index: i,
                      id: page.items[i].title.id,
                      child: _Episode(
                        page.items[i],
                        onOpen: () {
                          final e = page.items[i];
                          final routes = ref.read(openRoutesProvider.notifier);
                          Navigator.of(context).pop();
                          routes.open(
                            series,
                            season: e.seasonNumber,
                            episodeId: e.title.id,
                          );
                        },
                      ),
                    ),
                  ),
                ),
        ),
        const SizedBox(height: Space.s24),
        DialogActions(
          children: [
            SButton(
              label: 'Close',
              onPressed: () => Navigator.of(context).pop(),
            ),
          ],
        ),
      ],
    );
  }
}

class _Episode extends StatelessWidget {
  const _Episode(this.episode, {required this.onOpen});

  final ImdbEpisode episode;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final code = episodeCode(episode.seasonNumber, episode.episodeNumber);
    final date = partialDateLabel(episode.releaseDate);
    return Interactive(
      onTap: onOpen,
      semanticLabel: [code, episode.title.title, ?date].join(', '),
      builder: (context, s) => AnimatedContainer(
        duration: Motion.hover,
        curve: Motion.change,
        padding: const EdgeInsets.symmetric(
          horizontal: Space.s8,
          vertical: Space.s12,
        ),
        decoration: BoxDecoration(
          color: s.pressed
              ? c.statePressed
              : s.hovered
              ? c.stateHover
              : c.stateHover.clear,
          borderRadius: BorderRadius.circular(Radii.control),
        ),
        child: Row(
          spacing: Space.s12,
          children: [
            Text(
              code,
              style: context.type.technical.copyWith(
                color: c.foregroundSecondary,
              ),
            ),
            Expanded(
              child: Text(
                episode.title.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.type.label.copyWith(color: c.foreground),
              ),
            ),
            if (date != null)
              Text(
                date,
                style: context.type.caption.copyWith(color: c.foregroundMuted),
              ),
          ],
        ),
      ),
    );
  }
}
