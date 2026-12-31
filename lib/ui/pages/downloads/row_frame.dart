import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../imdb/models.dart';
import '../../../player/models.dart';
import '../../components/artwork_frame.dart';
import '../../components/buttons.dart';
import '../../components/cards/card_parts.dart';
import '../../components/interactive.dart';
import '../../components/selection/selection_item.dart';
import '../../components/title_artwork.dart';
import '../../components/title_link.dart';
import '../../shared/download_actions.dart';
import '../../shared/layout/adaptive.dart';
import '../../shared/theme/theme.dart';
import '../../shared/title_format.dart';
import '../../shared/title_route.dart';

/// A status line's role: queued and paused are neutral, moving is info,
/// done is success and a failure is error.
enum RowTone { neutral, info, success, error }

typedef RowStatus = (IconData icon, String label, RowTone tone);

/// [actions] keyed by what they do, unless they already are: as they change
/// with a download's state, focus and a press must not pass from one to
/// another that takes its place.
List<Widget> keyedActions(List<Widget> actions) => [
  for (final action in actions)
    action.key == null && action is SIconButton
        ? KeyedSubtree(key: ValueKey(action.tooltip), child: action)
        : action,
];

/// What every Downloads row shares: the item's still with its code stamp,
/// its names, a status line, the transfer's [facts] and trailing
/// [actions]. A row on the page plane that plays on tap. With a TV remote
/// its names are no links, so Right goes straight to the actions; the last
/// of those opens the title.
class DownloadRowFrame extends StatelessWidget {
  const DownloadRowFrame({
    super.key,
    required this.item,
    required this.status,
    required this.facts,
    required this.onTap,
    this.note,
    this.actions = const [],
    this.compact = false,
    this.selectionId,
  });

  final PlaybackItem item;
  final RowStatus status;

  /// Size, speeds and a track, beside the names; beneath with [actions]
  /// on compact.
  final Widget facts;
  final VoidCallback onTap;

  /// A muted line under the facts, e.g. why a download failed.
  final String? note;
  final List<Widget> actions;
  final bool compact;

  /// What the row is selected by; null for one that cannot be.
  final String? selectionId;

  @override
  Widget build(BuildContext context) =>
      SelectionItem(id: selectionId, builder: _build);

  Widget _build(BuildContext context, ItemSelection selection) {
    final c = context.colors;
    final actions = [
      ...keyedActions(this.actions),
      if (context.input == InputMode.remote) _MoreInfo(item),
    ];
    return Interactive(
      borderRadius: Radii.card,
      onTap: selection.tap(onTap),
      excludeChildSemantics: false,
      selected: selection.selecting ? selection.selected : null,
      semanticLabel: selection.selecting && selection.selectable
          ? 'Select ${itemLabel(item)}, ${status.$2}'
          : 'Play ${itemLabel(item)}, ${status.$2}',
      builder: (context, s) => AnimatedContainer(
        duration: Motion.hover,
        curve: Motion.change,
        padding: const EdgeInsets.all(Space.s12),
        decoration: BoxDecoration(
          color: s.pressed
              ? c.statePressed
              : s.hovered
              ? c.stateHover
              : selection.selected
              ? c.selection
              : c.stateHover.clear,
          borderRadius: BorderRadius.circular(Radii.card),
        ),
        child: selection.contents(
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  SizedBox(
                    width: compact ? 96 : 128,
                    child: AspectRatio(
                      aspectRatio: 16 / 9,
                      child: ArtworkFrame(
                        active: s.hovered || s.focused,
                        artwork: item.title.poster != null
                            ? TitleArtwork(image: item.title.poster)
                            : TitleBackdrop(title: item.series ?? item.title),
                        hoverOverlay: selection.selecting
                            ? null
                            : const Center(
                                child: OverlayGlyph(
                                  Icons.play_arrow_rounded,
                                  primary: true,
                                ),
                              ),
                        decorations: [
                          if (item.isEpisode)
                            Positioned(
                              left: Space.s4,
                              top: Space.s4,
                              child: OverlayBadge(
                                episodeCode(item.season, item.episode),
                                technical: true,
                                dense: true,
                              ),
                            ),
                          if (selection.selecting && selection.selectable)
                            Positioned(
                              right: Space.s4,
                              top: Space.s4,
                              child: SelectionMark(selection.selected),
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: Space.s16),
                  Expanded(
                    child: _Details(
                      item,
                      status,
                      facts: compact ? null : facts,
                      note: note,
                      // On touch a long press selects the row instead.
                      previews:
                          !(selection.selectable && context.input.isTouch),
                    ),
                  ),
                  if (!compact) ...[
                    const SizedBox(width: Space.s8),
                    ...actions,
                  ],
                ],
              ),
              // A phone's text column is too narrow for the transfer's facts
              // and the actions too; they go beneath, leaving the names theirs.
              if (compact) ...[
                const SizedBox(height: Space.s8),
                Row(
                  children: [
                    Expanded(child: facts),
                    if (actions.isNotEmpty) const SizedBox(width: Space.s8),
                    ...actions,
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _MoreInfo extends ConsumerWidget {
  const _MoreInfo(this.item);

  final PlaybackItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) => SIconButton(
    icon: Icons.info_outline_rounded,
    tooltip: 'More info',
    onPressed: () => ref.openTitle(
      item.series ?? item.title,
      season: item.season,
      episodeId: item.isEpisode ? item.title.id : null,
    ),
  );
}

class _Details extends StatelessWidget {
  const _Details(
    this.item,
    this.status, {
    this.facts,
    this.note,
    required this.previews,
  });

  final PlaybackItem item;
  final RowStatus status;
  final Widget? facts;
  final String? note;

  /// Names show a preview, on a long press where there is no pointer.
  final bool previews;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final links = context.input != InputMode.remote;
    final (icon, label, tone) = status;
    final color = switch (tone) {
      RowTone.neutral => c.foregroundSecondary,
      RowTone.info => c.info,
      RowTone.success => c.success,
      RowTone.error => c.error,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (item.series case final series?)
          links
              ? TitleLink(
                  title: series,
                  season: item.season,
                  preview: previews,
                  child: CardEyebrow(series.title),
                )
              : CardEyebrow(series.title),
        links
            ? TitleLink(
                title: item.series ?? item.title,
                episode: item.isEpisode
                    ? ImdbEpisode(
                        title: item.title,
                        seasonNumber: item.season,
                        episodeNumber: item.episode,
                      )
                    : null,
                season: item.season,
                preview: previews,
                child: CardTitle(item.name, large: true),
              )
            : CardTitle(item.name, large: true),
        const SizedBox(height: Space.s4),
        Row(
          children: [
            Icon(icon, size: 14, color: color),
            const SizedBox(width: Space.s4),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.type.caption.copyWith(
                  color: color,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
        if (facts case final facts?) ...[
          const SizedBox(height: Space.s2),
          facts,
        ],
        if (note case final note?) ...[
          const SizedBox(height: Space.s4),
          Text(
            note,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: context.type.caption.copyWith(color: c.foregroundMuted),
          ),
        ],
      ],
    );
  }
}
