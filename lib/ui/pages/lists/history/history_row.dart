import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../watching/history_log.dart';
import '../../../../watching/models.dart';
import '../../../components/buttons.dart';
import '../../../components/cards/card_parts.dart';
import '../../../components/interactive.dart';
import '../../../components/progress_track.dart';
import '../../../components/selection/selection_item.dart';
import '../../../components/surface.dart';
import '../../../components/title_artwork.dart';
import '../../../components/title_link.dart';
import '../../../shared/layout/adaptive.dart';
import '../../../shared/play_route.dart';
import '../../../shared/theme/theme.dart';
import '../../../shared/title_format.dart';
import '../../../shared/title_route.dart';
import 'history_format.dart';
import 'history_removal.dart';

/// One movie or episode, or a run of episodes folded into one row with a
/// track each. A tap opens what it names, or unfolds a run. Within an
/// unfolded run each episode is a [nested] row of its own.
class HistoryRow extends ConsumerWidget {
  const HistoryRow({
    super.key,
    required this.entries,
    this.nested = false,
    this.unfolded = false,
    this.onToggle,
    this.selectionId,
    required this.compact,
  });

  /// Newest first; more than one for a run.
  final List<WatchEntry> entries;
  final bool nested;
  final bool unfolded;

  /// Folds or unfolds a run.
  final VoidCallback? onToggle;

  /// Null while the row's episodes are selected one by one instead.
  final String? selectionId;
  final bool compact;

  static const _thumb = 40.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) => SelectionItem(
    id: selectionId,
    builder: (context, selection) => _build(context, ref, selection),
  );

  Widget _build(BuildContext context, WidgetRef ref, ItemSelection selection) {
    final c = context.colors;
    final latest = entries.first;
    final run = entries.length > 1;
    final time = TimeOfDay.fromDateTime(latest.updatedAt).format(context);
    final selectable = selection.selecting && selection.selectable;
    final named = [
      latest.show.title,
      if (run)
        '${entries.length} episodes'
      else if (latest.isEpisode)
        '${episodeCode(latest.season, latest.episode)} ${latest.title.title}',
    ].join(', ');
    return Interactive(
      borderRadius: Radii.control,
      onTap: selection.tap(
        onToggle ??
            () => ref.openTitle(
              latest.show,
              season: latest.season,
              episodeId: latest.isEpisode ? latest.id : null,
            ),
      ),
      excludeChildSemantics: false,
      selected: selectable ? selection.selected : null,
      semanticLabel: [
        if (selectable) 'Select $named' else named,
        if (run)
          unfolded ? 'fold' : 'show each'
        else ...[
          if (latest.again) 'watched again',
          if (!latest.seen) '${stampLabel(latest.remaining)} left',
        ],
        time,
      ].join(', '),
      builder: (context, s) => AnimatedContainer(
        duration: Motion.hover,
        curve: Motion.change,
        padding: const EdgeInsets.all(Space.s8),
        decoration: BoxDecoration(
          color: s.pressed
              ? c.statePressed
              : s.hovered
              ? c.stateHover
              : selection.selected
              ? c.selection
              : c.stateHover.clear,
          borderRadius: BorderRadius.circular(Radii.control),
        ),
        child: selection.contents(
          Row(
            children: [
              _lead(context, latest, selectable ? selection.selected : null),
              const SizedBox(width: Space.s12),
              Expanded(
                child: _Words(row: this, time: compact ? time : null),
              ),
              if (!compact) ...[
                const SizedBox(width: Space.s12),
                Text(
                  time,
                  style: context.type.technical.copyWith(
                    color: c.foregroundMuted,
                  ),
                ),
              ],
              const SizedBox(width: Space.s4),
              if (run)
                SizedBox.square(
                  dimension: context.density.iconButton,
                  child: AnimatedRotation(
                    turns: unfolded ? .5 : 0,
                    duration: Motion.hover,
                    child: Icon(
                      Icons.expand_more_rounded,
                      size: IconSizes.control,
                      color: c.foregroundSecondary,
                    ),
                  ),
                )
              // A phone keeps the room for the name; opening it plays too.
              else if (!compact || !latest.seen)
                SIconButton(
                  icon: latest.seen
                      ? Icons.replay_rounded
                      : Icons.play_arrow_rounded,
                  tooltip: latest.seen ? 'Play again' : 'Resume',
                  onPressed: () => ref.resume(latest),
                ),
              SIconButton(
                icon: Icons.close_rounded,
                // Down every row, it must stay quieter than the names.
                glyph: Icon(
                  Icons.close_rounded,
                  size: IconSizes.control,
                  color: c.foregroundMuted,
                ),
                tooltip: run
                    ? 'Remove all ${entries.length} from history'
                    : 'Remove from history',
                onPressed: () => removeFromHistory(context, entries),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// The poster or, in a run that already shows it, the episode's number.
  Widget _lead(BuildContext context, WatchEntry latest, bool? selected) {
    final mark = selected == null ? null : SelectionMark(selected);
    if (nested) {
      return SizedBox(
        width: _thumb,
        child: Center(
          child:
              mark ??
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  'E${latest.episode ?? '?'}',
                  maxLines: 1,
                  style: context.type.technical.copyWith(
                    color: context.colors.foregroundSecondary,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
        ),
      );
    }
    return Stack(
      alignment: Alignment.center,
      children: [
        DepthBox(
          style: context.depth.of(SurfaceDepth.raised),
          radius: Radii.chip,
          width: _thumb,
          height: _thumb * 3 / 2,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(Radii.chip),
            child: TitleArtwork(image: latest.show.poster),
          ),
        ),
        ?mark,
      ],
    );
  }
}

class _Words extends StatelessWidget {
  const _Words({required this.row, this.time});

  final HistoryRow row;

  /// Set where there is no column for it.
  final String? time;

  @override
  Widget build(BuildContext context) {
    final entries = row.entries, latest = entries.first;
    final run = entries.length > 1;
    final title = CardTitle(
      row.nested ? latest.title.title : latest.show.title,
    );
    final partway = !run && !latest.seen;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // A tap on a run unfolds it, so its name leads to the series.
        if (run && context.input == InputMode.pointer)
          TitleLink(title: latest.show, season: latest.season, child: title)
        else
          title,
        if (!row.nested)
          Text(
            run
                ? '${episodesLabel(entries)} · ${entries.length} episodes'
                : latest.isEpisode
                ? '${episodeCode(latest.season, latest.episode)} · '
                      '${latest.title.title}'
                : [
                    kindLabel(latest.title),
                    ?yearLabel(latest.title),
                  ].join(' · '),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: context.type.bodySmall.copyWith(
              color: context.colors.foregroundSecondary,
            ),
          ),
        if (run || partway) ...[
          const SizedBox(height: Space.s4),
          Row(
            children: [
              Flexible(child: _Tracks(entries)),
              if (partway) ...[
                const SizedBox(width: Space.s8),
                Flexible(
                  child: MetaLine([
                    MetaItem('${stampLabel(latest.remaining)} left'),
                  ]),
                ),
              ],
            ],
          ),
        ],
        if (time != null || (!run && latest.again))
          MetaLine([
            if (!run && latest.again)
              const MetaItem('Watched again', icon: Icons.repeat_rounded),
            if (time case final time?) MetaItem(time),
          ]),
      ],
    );
  }
}

/// How far each of [entries] got, in the order they were watched.
class _Tracks extends StatelessWidget {
  const _Tracks(this.entries);

  final List<WatchEntry> entries;

  /// More would be too short to tell apart.
  static const _most = 16;

  @override
  Widget build(BuildContext context) {
    if (entries.length > _most) return const SizedBox.shrink();
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: entries.length == 1 ? 120 : entries.length * 28,
      ),
      child: Row(
        spacing: Space.s4,
        children: [
          for (final e in entries.reversed)
            Expanded(child: ProgressTrack.value(e.seen ? 1 : e.progress)),
        ],
      ),
    );
  }
}
