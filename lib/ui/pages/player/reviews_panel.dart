import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../imdb/models.dart';
import '../../../player/models.dart';
import '../../../shared/net/online.dart';
import '../../../titles/paged.dart';
import '../../../titles/reviews.dart';
import '../../components/buttons.dart';
import '../../components/chips.dart';
import '../../components/load_error.dart';
import '../../components/section_header.dart';
import '../../components/shelf_more.dart';
import '../../shared/theme/theme.dart';
import 'menu_rows.dart';
import 'player_layout.dart';
import 'side_panel.dart';
import 'review_post.dart';

/// What viewers made of what is playing, read beside it. An episode has
/// reviews of its own; its show's stand in until someone has written one,
/// and can be chosen at any time. Those that reveal the plot wait to be
/// asked for.
class ReviewsPanel extends ConsumerStatefulWidget {
  const ReviewsPanel({super.key, required this.item, required this.onClose});

  final PlaybackItem item;
  final VoidCallback onClose;

  @override
  ConsumerState<ReviewsPanel> createState() => _ReviewsPanelState();
}

class _ReviewsPanelState extends ConsumerState<ReviewsPanel> {
  /// Whether the viewer chose the show's reviews over the episode's; null
  /// until they choose.
  bool? _show;

  AsyncValue<Paged<ImdbReview>> _watch(String id, {required bool spoilers}) =>
      ref.watch(titleReviewsProvider((id: id, spoilers: spoilers)));

  /// There are none to read for [id], not even ones with spoilers.
  bool _none(String id) =>
      _watch(
            id,
            spoilers: ref.watch(showSpoilersProvider(id)),
          ).value?.items.isEmpty ==
          true &&
      _watch(id, spoilers: true).value?.items.isEmpty == true;

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final ofShow = item.isEpisode && (_show ?? _none(item.id));
    final id = ofShow ? item.titleId : item.id;
    final spoilers = ref.watch(showSpoilersProvider(id));
    final reviews = _watch(id, spoilers: spoilers);
    final paged = reviews.value;
    final layout = context.playerLayout;
    final dense = layout.handheld, bare = layout.panelsSkipHeadings;
    final close = SIconButton(
      icon: Icons.close_rounded,
      tooltip: 'Close (e)',
      onPressed: widget.onClose,
    );
    final chips = [
      if (item.isEpisode) ...[
        SChip(
          label: 'This episode',
          selected: !ofShow,
          onTap: () => setState(() => _show = false),
        ),
        SChip(
          label: 'Whole show',
          selected: ofShow,
          onTap: () => setState(() => _show = true),
        ),
      ],
      SChip(
        label: bare ? 'Spoilers' : 'Show spoilers',
        semanticLabel: 'Show spoilers',
        selected: spoilers,
        onTap: () => ref.read(showSpoilersProvider(id).notifier).set(!spoilers),
      ),
    ];
    // Sized by the player's panel slot.
    return PlayerMenuSurface(
      padding: playerPanelPadding(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (bare)
            Row(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(spacing: Space.s8, children: chips),
                  ),
                ),
                close,
              ],
            )
          else ...[
            SectionHeader(
              icon: Icons.rate_review_outlined,
              title: 'Reviews',
              subtitle: ofShow ? item.series!.title : item.name,
              count: paged == null || paged.items.isEmpty
                  ? null
                  : paged.countLabel,
              tile: !dense,
              action: close,
            ),
            SizedBox(height: dense ? 0 : Space.s12),
            Wrap(spacing: Space.s8, children: chips),
            const SizedBox(height: Space.s4),
          ],
          Expanded(
            child: _list(context, (id: id, spoilers: spoilers), reviews),
          ),
        ],
      ),
    );
  }

  Widget _list(
    BuildContext context,
    ReviewsKey key,
    AsyncValue<Paged<ImdbReview>> reviews,
  ) {
    final provider = titleReviewsProvider(key);
    final paged = reviews.value;
    if (paged == null) {
      if (reviews.isLoading && !reviews.retrying) {
        return ListView(
          physics: const NeverScrollableScrollPhysics(),
          children: const [
            ReviewPostSkeleton(),
            ReviewPostSkeleton(),
            ReviewPostSkeleton(),
          ],
        );
      }
      return _top(
        ref.watch(onlineProvider)
            ? LoadError(
                message: "Couldn't load reviews.",
                onRetry: () => ref.invalidate(provider),
              )
            : _note(context, 'Reviews need a connection.'),
      );
    }
    if (paged.items.isEmpty) {
      final hidden =
          !key.spoilers &&
          _watch(key.id, spoilers: true).value?.items.isEmpty == false;
      return _top(
        _note(
          context,
          hidden ? 'Every review here gives away the plot.' : 'No reviews yet.',
        ),
      );
    }
    return ListView.separated(
      // Others start from their own top.
      key: ValueKey(key),
      itemCount: paged.items.length + (paged.hasMore ? 1 : 0),
      separatorBuilder: (context, _) =>
          Divider(height: 1, color: context.colors.borderSubtle),
      itemBuilder: (context, i) => i == paged.items.length
          ? ShelfMore(
              paged: paged,
              onMore: ref.read(provider.notifier).loadMore,
              skeleton: const ReviewPostSkeleton(),
            )
          : ReviewPost(paged.items[i], key: ValueKey(paged.items[i].id)),
    );
  }

  Widget _top(Widget child) => Align(
    alignment: Alignment.topLeft,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: Space.s12),
      child: child,
    ),
  );

  Widget _note(BuildContext context, String text) => Text(
    text,
    style: context.type.bodySmall.copyWith(
      color: context.colors.foregroundSecondary,
    ),
  );
}
