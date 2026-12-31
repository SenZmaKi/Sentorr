import 'package:flutter/material.dart';

import '../../shared/theme/theme.dart';
import '../../shared/layout/adaptive.dart';
import 'settings_category.dart';
import 'settings_search.dart';

/// Settings matching a search, from every category at once, the groups that
/// match best first.
class SettingsResults extends StatelessWidget {
  const SettingsResults({
    super.key,
    required this.query,
    required this.fuzzy,
    required this.nothing,
    required this.hits,
    required this.ranks,
    required this.onOpen,
  });

  final String query;
  final bool fuzzy;

  /// Whether the search settled without finding anything.
  final bool nothing;
  final SettingsHits? hits;

  /// How well each group matched, by its slot.
  final Map<Object, int> ranks;
  final ValueChanged<SettingsCategory> onOpen;

  @override
  Widget build(BuildContext context) {
    final search = SettingsSearch(query, fuzzy: fuzzy);
    var order = 0;
    final results = [
      for (final category in SettingsCategory.available)
        for (final (i, group) in category.groups.indexed)
          (category: category, slot: (category, i), group: group, at: order++),
    ];
    results.sort((a, b) {
      final better = (ranks[b.slot] ?? 0).compareTo(ranks[a.slot] ?? 0);
      return better != 0 ? better : a.at.compareTo(b.at);
    });
    return SettingsScroll([
      if (nothing)
        Padding(
          padding: const EdgeInsets.only(top: Space.s24),
          child: Text(
            'No settings match “$query”.',
            style: context.type.body.copyWith(
              color: context.colors.foregroundSecondary,
            ),
          ),
        ),
      for (final result in results)
        SettingsQuery(
          key: ValueKey(result.slot),
          search: search,
          hits: hits,
          slot: result.slot,
          category: result.category.title,
          onOpenCategory: () => onOpen(result.category),
          child: result.group,
        ),
    ]);
  }
}

/// Settings in one scrolling column of readable width.
class SettingsScroll extends StatelessWidget {
  const SettingsScroll(this.children, {super.key});

  final List<Widget> children;

  /// Settings rows hold a label column and a control; past this the pair
  /// drifts apart, so the open category caps here.
  static const _content = 760.0;

  /// Room between the content and a pointer's scrollbar.
  static const _scrollbarGap = Space.s32;

  static const maxWidth = _content + _scrollbarGap;

  // Keeps the content clear of a pointer's scrollbar, which stays over the
  // view's edge; touch scrollbars only show while scrolling.
  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: EdgeInsets.only(
      right: context.input.canHover ? _scrollbarGap : 0,
      bottom: Space.s24,
    ),
    child: Align(
      alignment: Alignment.topLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: _content),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    ),
  );
}
