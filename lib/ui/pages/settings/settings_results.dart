import 'package:flutter/material.dart';

import '../../shared/theme/theme.dart';
import '../../shared/layout/adaptive.dart';
import 'settings_category.dart';
import 'settings_search.dart';

/// Settings matching a search, from every category at once.
class SettingsResults extends StatelessWidget {
  const SettingsResults({
    super.key,
    required this.query,
    required this.fuzzy,
    required this.nothing,
    required this.hits,
    required this.onOpen,
  });

  final String query;
  final bool fuzzy;

  /// Whether the search settled without finding anything.
  final bool nothing;
  final SettingsHits? hits;
  final ValueChanged<SettingsCategory> onOpen;

  @override
  Widget build(BuildContext context) {
    final search = SettingsSearch(query, fuzzy: fuzzy);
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
      for (final category in SettingsCategory.available)
        SettingsQuery(
          // A category found by its own name shows everything in it.
          search: search.matches([category.title]) ? null : search,
          hits: hits,
          category: category.title,
          onOpenCategory: () => onOpen(category),
          child: category.content,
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
