import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../collections/watched.dart';
import '../../../imdb/models.dart';
import '../../../library/models.dart';
import '../../../library/notifier.dart';
import '../../../player/models.dart';
import '../../../player/queue_builder.dart';
import '../../../player/session.dart';
import '../../../sync/elsewhere.dart';
import '../../components/cards/card_parts.dart';
import '../../components/cards/episode_row.dart';
import '../../components/download_button.dart';
import '../../components/elsewhere_control.dart';
import '../../components/title_artwork.dart';
import '../../components/remote/remote.dart';
import '../../components/title_link.dart';
import '../../shared/play_route.dart';
import '../../shared/theme/theme.dart';
import '../../shared/title_format.dart';
import 'panel_list.dart';
import 'player_layout.dart';
import 'remote_scope.dart';

/// What the player calls its queue.
String queueLabel(QueueKind? kind) => switch (kind) {
  QueueKind.episodes => 'Episodes',
  QueueKind.collection => 'Collection',
  QueueKind.recommendations || null => 'Up next',
};

/// What [session]'s queue is called, also while it is still being put
/// together: a series' will be episodes.
String sessionQueueLabel(PlayerSession session) => queueLabel(
  session.queue?.kind ??
      (session.request is PlayEpisode ||
              session.request.subject.canHaveEpisodes == true
          ? QueueKind.episodes
          : null),
);

IconData queueIcon(String label) => label == queueLabel(null)
    ? Icons.playlist_play_rounded
    : Icons.video_library_outlined;

/// Whether [item] would play from a paired device's copy. Picking it then
/// goes through the launch, which offers streaming instead, rather than
/// jumping within the queue, which would play the copy without asking.
bool onlyElsewhere(WidgetRef ref, PlaybackItem item) {
  final here = ref.read(offlineStateProvider(item.id));
  if (here is Downloaded || here is Downloading) return false;
  return ref.read(elsewhereOfProvider(item.id))?.finished ?? false;
}

/// What pressing a panel's row does. A remote has no picture beside the panel
/// to look at, so playing something closes it, as does the [current] one.
VoidCallback? playFromPanel(
  BuildContext context,
  VoidCallback? play, {
  required bool current,
}) {
  final remote = PlayerRemoteScope.maybeOf(context);
  if (remote == null) return play;
  if (current) return remote.watch;
  if (play == null) return null;
  return () {
    play();
    remote.watch();
  };
}

/// A movie's queue as rows: its collection numbered in release order, then
/// what plays once that is done. For a series, the queued episodes stand in
/// for a season that cannot be listed. The playing one is marked.
class QueueList extends StatelessWidget {
  const QueueList({
    super.key,
    required this.queue,
    required this.currentKey,
    required this.onJump,
    this.season,
    this.onBrowse,
    this.elsewhere = false,
  });

  final PlayQueue queue;

  /// Only the episodes of this season; null for the whole queue.
  final int? season;

  /// Put on the playing row, for scrolling it into view.
  final Key currentKey;
  final ValueChanged<int> onJump;
  final VoidCallback? onBrowse;

  /// It plays on another device, so nothing here may start on this one.
  final bool elsewhere;

  @override
  Widget build(BuildContext context) {
    final collection = {...?queue.collection?.titles.map((t) => t.id)};
    // Films lead the queue, so the first other item starts the rest.
    final rest = collection.isEmpty
        ? -1
        : queue.items.indexWhere((i) => !collection.contains(i.id));
    final shown = [
      for (final (i, item) in queue.items.indexed)
        if (season == null || item.season == season) (i, item),
    ];
    return PanelList(
      children: [
        for (final (i, item) in shown) ...[
          if (i == rest)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                Space.s12,
                Space.s24,
                Space.s12,
                Space.s8,
              ),
              child: Text(
                'After the collection',
                style: context.type.label.copyWith(
                  color: context.colors.foregroundSecondary,
                ),
              ),
            )
          else if (i != shown.first.$1)
            const Divider(),
          _QueueRow(
            item,
            key: i == queue.index ? currentKey : null,
            number: collection.contains(item.id) ? i + 1 : null,
            current: i == queue.index,
            onJump: () => onJump(i),
            onBrowse: onBrowse,
            elsewhere: elsewhere,
          ),
        ],
      ],
    );
  }
}

class _QueueRow extends ConsumerWidget {
  const _QueueRow(
    this.item, {
    super.key,
    required this.number,
    required this.current,
    required this.onJump,
    required this.elsewhere,
    this.onBrowse,
  });

  final PlaybackItem item;

  /// Its place in the collection; null outside one.
  final int? number;
  final bool current;
  final VoidCallback onJump;
  final bool elsewhere;
  final VoidCallback? onBrowse;

  @override
  Widget build(BuildContext context, WidgetRef ref) => InitialFocus(
    enabled: current,
    child: EpisodeRow(
      compact: true,
      dense: context.playerLayout.handheld,
      selected: current,
      code: number == null ? null : '$number',
      name: item.name,
      nameLink: TitleLink(
        title: item.series ?? item.title,
        episode: item.isEpisode
            ? ImdbEpisode(
                title: item.title,
                seasonNumber: item.season,
                episodeNumber: item.episode,
              )
            : null,
        season: item.season,
        beforeOpen: onBrowse,
        // Its preview plays here.
        preview: !elsewhere,
        child: CardTitle(item.name, large: true),
      ),
      trailing: DownloadButton(item: item),
      meta: [
        if (number != null)
          if (yearLabel(item.title) case final year?) MetaItem(year),
        if (item.title.rating != null)
          MetaItem(
            item.title.rating!.toStringAsFixed(1),
            icon: Icons.star_rounded,
            technical: true,
          ),
        if (number == null && item.title.genres.isNotEmpty)
          MetaItem(item.title.genres.take(2).join(', ')),
        ?elsewhereFact(ref, item.id),
        if (number != null && ref.watch(movieSeenProvider(item.id)))
          const MetaItem('Watched', icon: Icons.check_rounded),
      ],
      plot: item.title.plot,
      duration: item.runtime == null ? null : stampLabel(item.runtime!),
      artwork: TitleBackdrop(title: item.title),
      semanticLabel: current
          ? 'Now playing: ${item.name}'
          : 'Play ${item.name}',
      onTap: playFromPanel(
        context,
        current
            ? null
            : () => !elsewhere && onlyElsewhere(ref, item)
                  ? ref.playItem(item)
                  : onJump(),
        current: current,
      ),
    ),
  );
}
