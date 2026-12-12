import 'package:flutter/material.dart';

import '../../../imdb/models.dart';
import '../../components/adaptive_sheet.dart';
import '../../components/buttons.dart';
import '../../components/dialog_actions.dart';
import '../../components/surface.dart';
import '../../shared/theme/theme.dart';
import '../../shared/title_format.dart';
import 'person_format.dart';

/// The full biography and every personal detail, behind the hero's
/// excerpt: a dialog from medium, a bottom sheet on a phone, like a full
/// review.
Future<void> showBiography(BuildContext context, ImdbPersonDetails person) =>
    showAdaptiveSheet<void>(
      context,
      maxWidth: 720,
      builder: (context) => _BiographySheet(person),
    );

class _BiographySheet extends StatelessWidget {
  const _BiographySheet(this.person);

  final ImdbPersonDetails person;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final paragraphs = [
      for (final p in (person.bio ?? '').split(RegExp(r'\n\s*\n')))
        if (p.trim().isNotEmpty) p.trim(),
    ];
    final facts = personFacts(person);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          person.name,
          style: context.type.title.copyWith(color: c.foreground),
        ),
        const SizedBox(height: Space.s16),
        Flexible(
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: Space.s12,
              children: [
                if (facts.isNotEmpty) ...[
                  _Facts(facts),
                  const SizedBox(height: Space.s4),
                ],
                for (final p in paragraphs)
                  Text(
                    p,
                    style: context.type.body.copyWith(
                      color: c.foregroundSecondary,
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: Space.s24),
        DialogActions(
          children: [
            SButton(
              label: 'Close',
              onPressed: () => Navigator.of(context).pop(),
            ),
          ],
        ),
      ],
    );
  }
}

/// Every personal detail IMDb has, as label and value pairs.
List<(String, String)> personFacts(ImdbPersonDetails p) => [
  if (_born(p) case final born?) ('Born', born),
  if (p.birthPlace case final place?) ('Birthplace', place),
  if (p.deathDate != null) ('Died', _died(p)),
  if (p.deathPlace case final place?) ('Place of death', place),
  if (p.height case final h?) ('Height', h),
  if (p.nicknames.isNotEmpty) ('Also known as', p.nicknames.join(', ')),
  if (p.professions.isNotEmpty) ('Works as', p.professions.join(', ')),
  if (p.meterRank case final r?)
    ('Popularity', '#${groupedCount(r)} on IMDb this week'),
  if (prestigeLabel(p.prestigiousAward) case final a?) ('Top award', a),
  if (awardsLabel(p) case final a?) ('All awards', a),
];

String? _born(ImdbPersonDetails p) {
  final d = p.birthDate;
  if (d == null) return null;
  final date = d.dateTime;
  final shown = date == null ? '${d.year ?? ''}' : dateLabel(date);
  if (p.deathDate != null) return shown;
  return lifeLabel(p)?.replaceFirst('Born ', '') ?? shown;
}

String _died(ImdbPersonDetails p) {
  final life = lifeLabel(p) ?? '';
  // "Nov 11, 1930 – Mar 4, 2019 (aged 88)" → "Mar 4, 2019 (aged 88)".
  final dash = life.indexOf(' – ');
  return dash < 0 ? life.replaceFirst('Died ', '') : life.substring(dash + 3);
}

/// Label and value pairs on one grouped surface, divided by hairlines.
class _Facts extends StatelessWidget {
  const _Facts(this.rows);

  final List<(String, String)> rows;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return DepthBox(
      style: context.depth.of(SurfaceDepth.raised),
      radius: Radii.card,
      child: Column(
        children: [
          for (final (i, (label, value)) in rows.indexed) ...[
            if (i > 0) Divider(height: 1, color: c.borderSubtle),
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: Space.s16,
                vertical: Space.s12,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 112,
                    child: Text(
                      label,
                      style: context.type.caption.copyWith(
                        color: c.foregroundMuted,
                        height: 20 / 12,
                      ),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      value,
                      style: context.type.bodySmall.copyWith(
                        color: c.foreground,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
