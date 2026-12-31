import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../imdb/models.dart';
import '../../components/adaptive_sheet.dart';
import '../../components/buttons.dart';
import '../../components/cards/card_parts.dart';
import '../../components/chips.dart';
import '../../components/dialog_actions.dart';
import '../../components/fact_table.dart';
import '../../components/reading_scroll.dart';
import '../../shared/layout/adaptive.dart';
import '../../shared/theme/theme.dart';
import '../../shared/title_format.dart';
import 'genre_link.dart';
import 'key_people.dart';
import 'reading_inset.dart';

/// A title's facts, what people compare first; [rating] where no poster
/// carries it.
List<MetaItem> titleFacts(
  ImdbTitle t,
  ImdbTitleDetails? d, {
  required bool rating,
}) {
  final episodes = d?.episodeCount;
  return [
    if (rating && t.rating != null)
      MetaItem(
        t.rating!.toStringAsFixed(1),
        icon: Icons.star_rounded,
        technical: true,
      ),
    if (t.voteCount != null) MetaItem('${compactCount(t.voteCount!)} votes'),
    if (yearLabel(t) case final year?)
      MetaItem(year, icon: Icons.calendar_today_outlined),
    if (lengthLabel(t, d) case final length?)
      MetaItem(
        length,
        icon: t.canHaveEpisodes == true
            ? Icons.layers_outlined
            : Icons.schedule_rounded,
      ),
    if (t.canHaveEpisodes == true && episodes != null && episodes > 0)
      MetaItem(
        '${groupedCount(episodes)} episodes',
        icon: Icons.format_list_numbered_rounded,
      ),
    if (d?.certificate case final rated?) MetaItem(rated),
  ];
}

/// Everything the hero has room only for the start of: the whole name and
/// synopsis, facts and key people.
Future<void> showAboutTitle(
  BuildContext context,
  ImdbTitle title,
  ImdbTitleDetails details,
) => showAdaptiveSheet<void>(
  context,
  maxWidth: 720,
  builder: (context) => _AboutTitle(title, details),
);

class _AboutTitle extends StatelessWidget {
  const _AboutTitle(this.title, this.details);

  final ImdbTitle title;
  final ImdbTitleDetails details;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final t = title;
    final d = details;
    final remote = context.input == InputMode.remote;
    final people = [
      for (final (role, credits) in keyPeople(d))
        KeyPeople(
          role: role,
          credits: credits,
          onOpen: () => Navigator.of(context).pop(),
        ),
    ];
    final facts = [
      if (d.originalTitle case final original? when original != t.title)
        ('Original title', original),
      if (partialDateLabel(d.releaseDate) case final date?) ('Released', date),
      if (lengthLabel(t, d) case final length?) ('Length', length),
      if (d.certificate case final rated?) ('Rated', rated),
      if (t.genres.isNotEmpty) ('Genres', t.genres.join(', ')),
      if (t.rating case final rating?)
        (
          'IMDb rating',
          [
            '${rating.toStringAsFixed(1)} out of 10',
            if (t.voteCount case final votes?) '${groupedCount(votes)} votes',
          ].join(', '),
        ),
    ];
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Flexible(
          child: ReadingScroll(
            label: 'About ${t.title}',
            child: ReadingInset(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: Space.s16,
                children: [
                  Text(
                    t.title,
                    style: context.type.title.copyWith(color: c.foreground),
                  ),
                  if (t.plot case final plot? when plot.isNotEmpty)
                    Text(
                      plot,
                      style: context.type.body.copyWith(
                        color: c.foregroundSecondary,
                      ),
                    ),
                  if (!remote) ...people,
                  if (facts.isNotEmpty) FactTable(facts),
                ],
              ),
            ),
          ),
        ),
        // Under a remote the text is one stop to read through, so what it
        // could open stands below it.
        if (remote) ...[
          for (final p in people)
            Padding(
              padding: const EdgeInsets.only(top: Space.s8),
              child: p,
            ),
          if (t.genres.any(canBrowse)) _Genres(t.genres),
        ],
        SizedBox(height: remote ? Space.s16 : Space.s24),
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

/// Genres to browse in Search, from a television where the hero has no room
/// for them.
class _Genres extends ConsumerWidget {
  const _Genres(this.genres);

  final List<String> genres;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Padding(
    padding: const EdgeInsets.only(top: Space.s8),
    child: Wrap(
      spacing: Space.s8,
      children: [
        for (final g in genres.where(canBrowse))
          SChip(
            label: g,
            semanticLabel: 'Browse $g',
            onTap: () {
              Navigator.of(context).pop();
              browseGenre(ref, g);
            },
          ),
      ],
    ),
  );
}
