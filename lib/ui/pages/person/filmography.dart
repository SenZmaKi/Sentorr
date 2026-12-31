import 'package:flutter/material.dart';

import '../../../imdb/models.dart';
import '../../../titles/paged.dart';
import '../../components/buttons.dart';
import '../../components/chips.dart';
import '../../components/load_error.dart';
import '../../components/motion.dart';
import '../../components/remote/remote.dart';
import '../../components/section_header.dart';
import '../../shared/layout/adaptive.dart';
import '../../shared/theme/theme.dart';
import '../title/route_memory.dart';
import '../title/row_focus.dart';
import 'career_strip.dart';
import 'credited_episodes.dart';
import 'filmography_loading.dart';
import 'filmography_row.dart';
import 'person_format.dart';

/// Everything they worked on, by role: a chip per role they have credits
/// in, the career strip for that role, then its credits newest first, or
/// best rated first on request.
class Filmography extends StatefulWidget {
  const Filmography({
    super.key,
    required this.personId,
    required this.credits,
    required this.onOpen,
    required this.onRetry,
    this.professions = const [],
    this.categoryId,
    this.compact = false,
  });

  final String personId;

  /// Null while the profile loads; may still be growing after.
  final Paged<ImdbFilmCredit>? credits;
  final ValueChanged<ImdbTitle> onOpen;

  /// Fetches the credits that failed to load.
  final VoidCallback onRetry;

  /// Their work, the main one first; decides the role shown first unless
  /// [categoryId], the role that led here, does.
  final List<String> professions;
  final String? categoryId;
  final bool compact;

  @override
  State<Filmography> createState() => _FilmographyState();
}

class _FilmographyState extends State<Filmography> {
  static const _kept = 'filmography';

  /// Fewer with a remote, which passes them one by one.
  int get _first => _remote ? 10 : 25;
  int get _step => _remote ? 25 : 50;
  bool _remote = false;
  CreditGroup? _group;
  bool _topRated = false;
  late int _shown;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final remote = context.input == InputMode.remote;
    if (_started && remote == _remote) return;
    _started = true;
    _remote = remote;
    final kept = RouteMemory.read<(CreditGroup?, bool, int)>(context, _kept);
    if (kept != null) {
      _group = kept.$1;
      _topRated = kept.$2;
    }
    _shown = kept?.$3 ?? _first;
  }

  bool _started = false;

  void _change(VoidCallback change) {
    setState(change);
    RouteMemory.write(context, _kept, (_group, _topRated, _shown));
  }

  void _pick(CreditGroup group) => _change(() {
    _group = group;
    _shown = _first;
  });

  /// Back to the roles and order at the section's head, from deep in it.
  /// After layout, as folding the list moves everything below it.
  void _toTop() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!mounted) return;
    if (_remote) {
      focusSection(context, choice: true);
      return;
    }
    Scrollable.ensureVisible(
      context,
      duration: reduceMotion(context) ? Duration.zero : Motion.artwork,
      curve: Motion.change,
    );
  });

  CreditGroup _initial(Map<CreditGroup, List<ImdbFilmCredit>> groups) {
    final led = CreditGroup.values
        .where((g) => g.categories.contains(widget.categoryId))
        .firstOrNull;
    return [
          ?led,
          for (final p in widget.professions) ?CreditGroup.ofProfession(p),
        ].where(groups.containsKey).firstOrNull ??
        groups.entries
            .reduce((a, b) => b.value.length > a.value.length ? b : a)
            .key;
  }

  @override
  Widget build(BuildContext context) {
    final credits = widget.credits;
    if (credits == null) return FilmographyLoading(compact: widget.compact);
    final groups = {
      for (final g in CreditGroup.values)
        if (g.of(credits.items) case final list when list.isNotEmpty) g: list,
    };
    if (groups.isEmpty) return const SizedBox.shrink();
    final group = groups.containsKey(_group) ? _group! : _initial(groups);
    final list = [...groups[group]!];
    if (_topRated) {
      list.sort((a, b) => (b.title.rating ?? 0).compareTo(a.title.rating ?? 0));
    }
    final shown = list.take(_shown).toList();
    String idOf(ImdbFilmCredit c) => '${c.title.id}/${c.categoryId}';
    // More may still come for any role.
    final more = credits.hasMore ? '+' : '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          icon: Icons.view_list_rounded,
          title: 'Filmography',
          subtitle: '${group.label}, in movies and series',
          count: '${list.length}$more',
        ),
        const SizedBox(height: Space.s16),
        // Roles first, then the order toggle, so the heading keeps its
        // width on a phone.
        FocusGroup(
          child: Wrap(
            spacing: Space.s8,
            runSpacing: Space.s8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (groups.length > 1) ...[
                for (final MapEntry(key: g, value: l) in groups.entries)
                  SChip(
                    label: '${g.label}  ${l.length}$more',
                    semanticLabel: '${g.label}, ${l.length}$more credits',
                    selected: g == group,
                    onTap: () => _pick(g),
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
                onTap: () => _change(() => _topRated = !_topRated),
              ),
            ],
          ),
        ),
        if (credits.error != null) ...[
          const SizedBox(height: Space.s16),
          LoadError(
            message:
                "Some of their work couldn't be loaded, so this list isn't "
                'complete.',
            onRetry: widget.onRetry,
          ),
        ] else if (credits.hasMore) ...[
          const SizedBox(height: Space.s12),
          Text(
            'Loading the rest of their work',
            style: context.type.bodySmall.copyWith(
              color: context.colors.foregroundSecondary,
            ),
          ),
        ],
        const SizedBox(height: Space.s24),
        CareerStrip(credits: list, onOpen: widget.onOpen),
        const SizedBox(height: Space.s24),
        RowFocus(
          ids: [for (final c in shown) idOf(c)],
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, c) in shown.indexed)
                FocusItem(
                  // Keyed by title and role, so reordering keeps hover state
                  // with its row.
                  key: ValueKey(idOf(c)),
                  index: i,
                  id: idOf(c),
                  child: FilmographyRow(
                    credit: c,
                    compact: widget.compact,
                    onOpen: () => widget.onOpen(c.title),
                    onEpisodes: c.episodeCount == null
                        ? null
                        : () => showCreditedEpisodes(
                            context,
                            personId: widget.personId,
                            series: c.title,
                            categories: group.categories,
                          ),
                    showYear:
                        _topRated || i == 0 || shown[i - 1].year != c.year,
                  ),
                ),
              if (list.length > _first)
                Padding(
                  padding: const EdgeInsets.only(top: Space.s8),
                  child: Wrap(
                    spacing: Space.s8,
                    runSpacing: Space.s8,
                    children: [
                      if (list.length > _shown)
                        SButton.ghost(
                          label:
                              'Show more (${shown.length} of ${list.length}$more)',
                          icon: Icons.expand_more_rounded,
                          onPressed: () => _change(() => _shown += _step),
                        ),
                      if (_shown > _first) ...[
                        SButton.ghost(
                          label: 'Show fewer',
                          icon: Icons.expand_less_rounded,
                          onPressed: () {
                            _change(() => _shown = _first);
                            _toTop();
                          },
                        ),
                        SButton.ghost(
                          label: 'Back to roles',
                          icon: Icons.arrow_upward_rounded,
                          onPressed: () {
                            _toTop();
                            WidgetsBinding.instance.scheduleFrame();
                          },
                        ),
                      ],
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
