import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../collections/models.dart';
import '../../components/buttons.dart';
import '../../components/title_link.dart';
import '../../shared/group_deletion.dart';
import '../../shared/theme/theme.dart';
import '../../shared/title_format.dart';
import 'download_groups.dart';

/// Heads a series' or [collection]'s finished downloads, opening its page.
/// A collection can be deleted from here; a series' seasons have their own
/// headings for that.
class CompleteHeading extends ConsumerWidget {
  const CompleteHeading(this.name, this.views, {super.key, this.collection});

  final String name;
  final List<DownloadView> views;
  final CollectionGroup<DownloadView>? collection;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Movies still on their way belong to the collection too.
    final movies = {
      for (final v in collection?.items ?? const <DownloadView>[]) v.entry.id,
    };
    final item = (collection?.items ?? views).first.entry.item;
    return _Row(
      heading: TitleLink(
        title: item.series ?? item.title,
        child: Text(
          name,
          style: context.type.subtitle.copyWith(
            color: context.colors.foreground,
          ),
        ),
      ),
      action: movies.isEmpty
          ? null
          : SIconButton(
              icon: Icons.delete_outline_rounded,
              tooltip: 'Delete collection',
              onPressed: () => ref.deleteCollection(context, name, movies),
            ),
    );
  }
}

/// Heads a season's finished episodes: its name, opening it on the series'
/// page, how much of it is here, and a way to delete it all.
class CompleteSeasonHeading extends ConsumerWidget {
  const CompleteSeasonHeading(this.views, {super.key});

  final List<DownloadView> views;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = context.colors;
    final n = views.length;
    final item = views.first.entry.item;
    final series = item.series!, season = item.season;
    return Padding(
      padding: const EdgeInsets.only(top: Space.s8),
      child: _Row(
        heading: Wrap(
          spacing: Space.s12,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            TitleLink(
              title: series,
              season: season,
              child: Text(
                'Season $season',
                style: context.type.label.copyWith(color: c.foreground),
              ),
            ),
            Text(
              '$n episode${n == 1 ? '' : 's'} · '
              '${sizeLabel(totalBytes(views))}',
              style: context.type.caption.copyWith(color: c.foregroundMuted),
            ),
          ],
        ),
        action: season == null
            ? null
            : SIconButton(
                icon: Icons.delete_outline_rounded,
                tooltip: 'Delete season $season',
                onPressed: () => ref.deleteSeason(context, (
                  series.id,
                  season,
                ), name: series.title),
              ),
      ),
    );
  }
}

/// A heading and its action, lined up with the rows' names and actions.
class _Row extends StatelessWidget {
  const _Row({required this.heading, this.action});

  final Widget heading;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: Space.s12),
    child: Row(
      children: [
        Expanded(
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: heading,
          ),
        ),
        ?action,
      ],
    ),
  );
}
