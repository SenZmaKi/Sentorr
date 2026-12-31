import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../shared/net/online.dart';
import '../../components/cards/card_skeleton.dart';
import '../../components/load_error.dart';
import '../../components/remote/remote.dart';
import '../../components/shelf.dart';
import '../../shared/theme/theme.dart';
import 'home_layout.dart';
import 'tv/billboard_info.dart';

/// A home row driven by an async list: skeletons while loading, an inline
/// retry on failure, and nothing at all when there is nothing to show.
/// Offline, a failed row steps aside: the offline notice explains it and
/// the row reloads once the connection is back.
class AsyncShelf<T> extends ConsumerWidget {
  const AsyncShelf({
    super.key,
    required this.icon,
    required this.title,
    required this.items,
    required this.spec,
    required this.cardBuilder,
    required this.onRetry,
    required this.idOf,
    this.infoOf,
    this.subtitle,
    this.subtitleLink,
    this.emptyMessage,
    this.loadingCardBuilder,
    this.count,
    this.action,
    this.gutter,
    this.top = Space.s40,
  });

  final IconData icon;
  final String title;
  final String? subtitle;

  /// Replaces [subtitle] when it names a title to open.
  final Widget? subtitleLink;
  final String? emptyMessage;
  final WidgetBuilder? loadingCardBuilder;

  /// Optional tally for the header once items arrive, e.g. "5 new".
  final String Function(int length)? count;
  final AsyncValue<List<T>> items;
  final CardSpec spec;
  final Widget Function(BuildContext context, T item, int index) cardBuilder;
  final VoidCallback onRetry;

  /// What tells an item apart, so tiles keep focus as others come and go.
  final Object Function(T item) idOf;

  /// What a television's billboard says of the item while it is focused.
  final BillboardInfo Function(T item, int index)? infoOf;

  /// Trailing control in the row's header, e.g. "See all".
  final Widget? action;

  /// Overrides the page's side inset, e.g. inside a narrower column.
  final double? gutter;

  /// Space above the row.
  final double top;

  /// [idOf] each item; a list may name one twice, and ids must be unique.
  List<Object> _ids(List<T> list) {
    final seen = <Object, int>{};
    return [
      for (final item in list)
        if (idOf(item) case final id)
          switch (seen[id] = (seen[id] ?? 0) + 1) {
            1 => id,
            final n => (id, n),
          },
    ];
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (emptyMessage == null &&
        items.hasError &&
        !items.hasValue &&
        !ref.watch(onlineProvider)) {
      return const SizedBox.shrink();
    }
    final layout = HomeLayout.of(context);
    final gutter = this.gutter ?? layout.insets.side;
    Shelf shelf({
      int length = 0,
      IndexedWidgetBuilder? builder,
      List<Object>? ids,
      Widget? message,
    }) => Shelf(
      // Tiles climb in as they arrive, and as the row scrolls to them.
      reveal: builder != null,
      icon: icon,
      title: title,
      subtitle: subtitle,
      subtitleLink: subtitleLink,
      count: length > 0 ? count?.call(length) : null,
      gutter: gutter,
      tileWidth: spec.width,
      tileHeight: spec.height,
      artworkHeight: spec.artworkHeight,
      itemCount: length,
      itemId: ids == null ? null : (i) => ids[i],
      itemBuilder: builder ?? (_, _) => const SizedBox.shrink(),
      message: message,
      action: action,
    );
    final content = items.when(
      skipLoadingOnReload: true,
      data: (list) => list.isEmpty
          ? emptyMessage == null
                ? null
                : shelf(
                    message: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(emptyMessage!, style: context.type.bodySmall),
                    ),
                  )
          : shelf(
              length: list.length,
              ids: _ids(list),
              builder: (context, i) {
                final card = cardBuilder(context, list[i], i);
                final info = layout.tv ? infoOf?.call(list[i], i) : null;
                return info == null
                    ? card
                    : BrowsedTile(info: info, child: card);
              },
            ),
      error: (_, _) => shelf(
        // An item of the row, so a remote sees all of it, and once the retry
        // works goes on to the tile that takes its place.
        message: FocusItem(
          index: 0,
          child: Align(
            alignment: Alignment.centerLeft,
            child: LoadError(
              message:
                  "Couldn't load ${title.toLowerCase()}. Check your connection.",
              onRetry: onRetry,
            ),
          ),
        ),
      ),
      loading: () => Shelf(
        icon: icon,
        title: title,
        subtitle: subtitle,
        subtitleLink: subtitleLink,
        gutter: gutter,
        tileWidth: spec.width,
        tileHeight: spec.height,
        artworkHeight: spec.artworkHeight,
        itemCount: 8,
        itemBuilder: (context, _) =>
            loadingCardBuilder?.call(context) ??
            Align(
              alignment: Alignment.topRight,
              child: SizedBox(
                width: spec.artworkWidth,
                child: CardSkeleton(
                  aspectRatio: spec.artworkWidth / spec.artworkHeight,
                ),
              ),
            ),
      ),
    );
    if (content == null) return const SizedBox.shrink();
    return Padding(
      padding: EdgeInsets.only(top: layout.tv ? math.min(top, Space.s24) : top),
      child: content,
    );
  }
}
