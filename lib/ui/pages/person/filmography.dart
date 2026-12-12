import 'package:flutter/material.dart';

import '../../../imdb/models.dart';
import '../../components/buttons.dart';
import '../../components/chips.dart';
import '../../components/section_header.dart';
import '../../components/skeleton.dart';
import '../../shared/theme/theme.dart';
import 'career_strip.dart';
import 'filmography_row.dart';
import 'person_format.dart';

/// Everything they worked on, by role: a chip per role they have credits
/// in, the career strip for that role, then its credits newest first, or
/// best rated first on request.
class Filmography extends StatefulWidget {
  const Filmography({
    super.key,
    required this.credits,
    required this.onOpen,
    this.compact = false,
  });

  /// Null while the profile loads.
  final List<ImdbFilmCredit>? credits;
  final ValueChanged<ImdbTitle> onOpen;
  final bool compact;

  @override
  State<Filmography> createState() => _FilmographyState();
}

class _FilmographyState extends State<Filmography> {
  static const _shown = 25;
  CreditGroup? _group;
  bool _topRated = false;
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final credits = widget.credits;
    if (credits == null) return _loading(context);
    final groups = {
      for (final g in CreditGroup.values)
        if (g.of(credits) case final list when list.isNotEmpty) g: list,
    };
    if (groups.isEmpty) return const SizedBox.shrink();
    // Acting leads when they act at all; otherwise their largest role.
    final group =
        _group ??
        (groups.containsKey(CreditGroup.acting)
            ? CreditGroup.acting
            : (groups.entries.toList()
                    ..sort((a, b) => b.value.length.compareTo(a.value.length)))
                  .first
                  .key);
    final list = [...groups[group]!];
    if (_topRated) {
      list.sort((a, b) => (b.title.rating ?? 0).compareTo(a.title.rating ?? 0));
    }
    final shown = _all ? list : list.take(_shown).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          icon: Icons.view_list_rounded,
          title: 'Filmography',
          count: '${list.length}',
        ),
        const SizedBox(height: Space.s16),
        // Roles first, then the order toggle, so the heading keeps its
        // width on a phone.
        Wrap(
          spacing: Space.s8,
          runSpacing: Space.s8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (groups.length > 1) ...[
              for (final MapEntry(key: g, value: l) in groups.entries)
                SChip(
                  label: '${g.label}  ${l.length}',
                  semanticLabel: '${g.label}, ${l.length} credits',
                  selected: g == group,
                  onTap: () => setState(() {
                    _group = g;
                    _all = false;
                  }),
                ),
              if (!widget.compact)
                SizedBox(
                  height: Space.s24,
                  child: VerticalDivider(
                    width: Space.s8,
                    color: context.colors.borderSubtle,
                  ),
                ),
            ],
            SChip(
              label: 'Top rated first',
              selected: _topRated,
              onTap: () => setState(() => _topRated = !_topRated),
            ),
          ],
        ),
        const SizedBox(height: Space.s24),
        CareerStrip(credits: list, onOpen: widget.onOpen),
        const SizedBox(height: Space.s24),
        for (final (i, c) in shown.indexed)
          FilmographyRow(
            // Keyed by title and role, so reordering keeps hover state
            // with its row.
            key: ValueKey('${c.title.id}/${c.categoryId}'),
            credit: c,
            compact: widget.compact,
            onOpen: () => widget.onOpen(c.title),
            showYear: _topRated || i == 0 || shown[i - 1].year != c.year,
          ),
        if (list.length > _shown)
          Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.only(top: Space.s8),
              child: SButton.ghost(
                label: _all ? 'Show fewer' : 'Show all ${list.length}',
                icon: _all
                    ? Icons.expand_less_rounded
                    : Icons.expand_more_rounded,
                onPressed: () => setState(() => _all = !_all),
              ),
            ),
          ),
      ],
    );
  }

  Widget _loading(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const SectionHeader(icon: Icons.view_list_rounded, title: 'Filmography'),
      const SizedBox(height: Space.s24),
      const Skeleton(height: 108, radius: Radii.control),
      const SizedBox(height: Space.s24),
      for (var i = 0; i < 6; i++)
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: Space.s8,
            vertical: Space.s8,
          ),
          child: Row(
            children: [
              SizedBox(width: widget.compact ? 40 : 56),
              const Skeleton(width: 40, height: 60, radius: Radii.chip),
              const SizedBox(width: Space.s12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: Space.s4,
                  children: [
                    Skeleton.text(widthFactor: 0.5, style: context.type.label),
                    Skeleton.text(
                      widthFactor: 0.3,
                      style: context.type.caption,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
    ],
  );
}
