import 'package:flutter/material.dart';

import '../../components/buttons.dart';
import '../../components/remote/remote.dart';
import '../../components/section_header.dart';
import '../../components/surface.dart';
import '../../shared/theme/theme.dart';
import 'reading_stop.dart';

/// Trivia and things they have said, side by side when [wide].
class PersonTrivia extends StatelessWidget {
  const PersonTrivia({
    super.key,
    required this.trivia,
    required this.quotes,
    required this.wide,
    required this.onMore,
  });

  final List<String> trivia;
  final List<String> quotes;
  final bool wide;

  /// Opens IMDb's full list, by its path under the person's page.
  final ValueChanged<String> onMore;

  @override
  Widget build(BuildContext context) {
    final sections = [
      if (trivia.isNotEmpty)
        _Notes(
          icon: Icons.lightbulb_outline_rounded,
          title: 'Trivia',
          notes: trivia,
          onMore: () => onMore('trivia'),
        ),
      if (quotes.isNotEmpty)
        _Notes(
          icon: Icons.format_quote_rounded,
          title: 'In their words',
          notes: quotes,
          onMore: () => onMore('quotes'),
          quoted: true,
        ),
    ];
    if (sections.isEmpty) return const SizedBox.shrink();
    if (wide && sections.length > 1) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: Space.s32,
        children: [for (final s in sections) Expanded(child: s)],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: Space.s48,
      children: sections,
    );
  }
}

class _Notes extends StatelessWidget {
  const _Notes({
    required this.icon,
    required this.title,
    required this.notes,
    required this.onMore,
    this.quoted = false,
  });

  final IconData icon;
  final String title;
  final List<String> notes;
  final VoidCallback onMore;

  /// Quotes hang a quotation mark in the margin, so the words lead.
  final bool quoted;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = context.type.bodySmall.copyWith(color: c.foregroundSecondary);
    // Down reads on through these before going to those beside them.
    return FocusGroup(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionHeader(
            icon: icon,
            title: title,
            subtitle: 'A few of those on IMDb',
            action: SButton.ghost(
              label: 'More on IMDb',
              icon: Icons.open_in_new_rounded,
              onPressed: onMore,
            ),
          ),
          const SizedBox(height: Space.s16),
          DepthBox(
            style: context.depth.of(SurfaceDepth.raised),
            radius: Radii.card,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, note) in notes.indexed) ...[
                  if (i > 0) Divider(height: 1, color: c.borderSubtle),
                  ReadingStop(
                    child: Padding(
                      padding: const EdgeInsets.all(Space.s16),
                      child: quoted
                          ? Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '“',
                                  style: context.type.title.copyWith(
                                    color: c.foregroundMuted,
                                    height: 1,
                                  ),
                                ),
                                const SizedBox(width: Space.s8),
                                Expanded(
                                  child: Text(
                                    note,
                                    style: text.copyWith(color: c.foreground),
                                  ),
                                ),
                              ],
                            )
                          : Text(note, style: text),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
