import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/net/online.dart';
import '../../../titles/reviews.dart';
import '../../components/cards/review_card.dart';
import '../../components/cards/review_card_skeleton.dart';
import '../../components/chips.dart';
import '../../components/load_error.dart';
import '../../components/section_header.dart';
import '../../components/shelf.dart';
import '../../components/shelf_more.dart';
import '../../shared/layout/adaptive.dart';
import '../../shared/theme/theme.dart';
import 'review_dialog.dart';
import 'route_memory.dart';
import 'title_shelves.dart';

/// Viewer reviews, spoilers hidden unless the viewer asks for them. Absent
/// when the title has none, or offline; skeletons reserve loading space.
///
/// With a TV remote the spoilers toggle stands under the row, the last thing
/// on the page: one press from any review, and past none of them.
class ReviewsShelf extends ConsumerWidget {
  const ReviewsShelf({super.key, required this.titleId, required this.layout});

  final String titleId;
  final TitleShelfLayout layout;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final spoilers = ref.watch(showSpoilersProvider(titleId));
    final toggle = SChip(
      label: 'Show spoilers',
      selected: spoilers,
      onTap: () =>
          ref.read(showSpoilersProvider(titleId).notifier).set(!spoilers),
    );
    if (context.input != InputMode.remote) {
      return _reviews(context, ref, spoilers, toggle) ??
          const SizedBox.shrink();
    }
    final reviews = _reviews(context, ref, spoilers, null);
    if (reviews == null) return const SizedBox.shrink();
    return RouteSection(
      id: 'reviews',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: Space.s16,
        children: [
          reviews,
          Padding(padding: layout.insets.horizontal, child: toggle),
        ],
      ),
    );
  }

  /// Null when there is nothing to show.
  Widget? _reviews(
    BuildContext context,
    WidgetRef ref,
    bool spoilers,
    Widget? toggle,
  ) {
    final provider = titleReviewsProvider((id: titleId, spoilers: spoilers));
    final async = ref.watch(provider);
    final reviews = async.value;
    Widget section(Widget child) => Padding(
      padding: layout.insets.horizontal,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: Space.s16,
        children: [
          SectionHeader(
            icon: Icons.rate_review_outlined,
            title: 'Reviews',
            action: toggle,
          ),
          child,
        ],
      ),
    );
    Widget note(String text) => section(
      Text(
        text,
        style: context.type.bodySmall.copyWith(
          color: context.colors.foregroundSecondary,
        ),
      ),
    );
    // A failure is tried again on its own; the viewer need not wait for it.
    if (reviews == null && (!async.isLoading || async.retrying)) {
      return ref.watch(onlineProvider)
          ? section(
              LoadError(
                message: "Couldn't load reviews.",
                onRetry: () => ref.invalidate(provider),
              ),
            )
          : null;
    }
    if (reviews != null && reviews.items.isEmpty) {
      if (spoilers) return note('No reviews yet.');
      // Spoilers may be all there is, which is worth saying.
      final all = ref.watch(
        titleReviewsProvider((id: titleId, spoilers: true)),
      );
      return all.value?.items.isNotEmpty == true
          ? note('Every review here gives away the plot.')
          : null;
    }
    final h = ReviewCard.height(layout.lines);
    return LayoutBuilder(
      builder: (context, constraints) => Shelf(
        icon: Icons.rate_review_outlined,
        title: 'Reviews',
        count: reviews?.countLabel,
        action: toggle,
        gutter: layout.insets.side,
        tileWidth: layout.reviewWidth,
        tileHeight: h,
        artworkHeight: h,
        // Fill the available row and keep another tile beyond its edge.
        itemCount: reviews == null
            ? (constraints.maxWidth / (layout.reviewWidth + Space.s16)).ceil() +
                  1
            : reviews.items.length + (reviews.hasMore ? 1 : 0),
        itemId: (i) => reviews?.items.elementAtOrNull(i)?.id,
        reveal: reviews != null,
        itemBuilder: (context, i) {
          if (reviews == null) return const ReviewCardSkeleton();
          if (i == reviews.items.length) {
            return ShelfMore(
              paged: reviews,
              onMore: ref.read(provider.notifier).loadMore,
              skeleton: const ReviewCardSkeleton(),
            );
          }
          final r = reviews.items[i];
          return ReviewCard(
            headline: r.title ?? 'Review',
            excerpt: r.content!,
            score: r.rating,
            byline: reviewByline(r),
            likes: r.upVotes,
            dislikes: r.downVotes,
            spoiler: r.spoiler == true,
            onTap: () => showReview(context, r),
          );
        },
      ),
    );
  }
}
