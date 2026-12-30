import '../../../imdb/models.dart';
import '../../shared/title_format.dart';

/// Filmography groups, in the order a viewer looks for them. IMDb's
/// category IDs fold in: actress with actor, creator with writer.
enum CreditGroup {
  acting('Acting', {'actor', 'actress'}),
  directing('Directing', {'director'}),
  writing('Writing', {'writer', 'creator'}),
  producing('Producing', {'producer'});

  const CreditGroup(this.label, this.categories);
  final String label;
  final Set<String> categories;

  /// The credits in this group, one per title: a writer who also created
  /// a series has one row with both roles.
  List<ImdbFilmCredit> of(List<ImdbFilmCredit> credits) {
    final byTitle = <String, ImdbFilmCredit>{};
    for (final c in credits) {
      if (!categories.contains(c.categoryId)) continue;
      final seen = byTitle[c.title.id];
      byTitle[c.title.id] = seen == null ? c : _merge(seen, c);
    }
    return byTitle.values.toList();
  }

  /// The group of IMDb's [profession], e.g. "Actress".
  static CreditGroup? ofProfession(String profession) {
    final id = profession.toLowerCase();
    return values.where((g) => g.categories.contains(id)).firstOrNull;
  }
}

/// Two roles on one title as one credit. Their episodes may overlap, so the
/// count is the larger role's, marked as not being all.
ImdbFilmCredit _merge(ImdbFilmCredit a, ImdbFilmCredit b) {
  final (x, y) = (a.episodeCount, b.episodeCount);
  final years = [
    for (final (from, to) in [?a.episodeYears, ?b.episodeYears]) ...[
      from,
      to ?? from,
    ],
  ]..sort();
  return ImdbFilmCredit(
    title: a.title,
    categoryId: a.categoryId,
    category: a.category,
    characters: {...a.characters, ...b.characters}.toList(),
    jobs: {
      ...a.jobs.isEmpty ? [a.category] : a.jobs,
      ...b.jobs.isEmpty ? [b.category] : b.jobs,
    }.toList(),
    episodeCount: x == null || y == null ? x ?? y : (x > y ? x : y),
    episodeYears: years.isEmpty ? null : (years.first, years.last),
    moreEpisodes: a.moreEpisodes || (x != null && y != null && x != y),
  );
}

/// Who they played, or what they did: "Cobb", "executive producer".
String? roleLabel(ImdbFilmCredit c) {
  if (c.characters.isNotEmpty) return c.characters.join(' / ');
  final jobs = {for (final j in c.jobs) j.toLowerCase()};
  // "Producer" under Producing says nothing the group does not.
  jobs.remove(c.category.toLowerCase());
  return jobs.isEmpty ? null : _sentence(jobs.join(', '));
}

String _sentence(String s) =>
    s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

int? _age(DateTime from, DateTime to) {
  var years = to.year - from.year;
  if (to.month < from.month || (to.month == from.month && to.day < from.day)) {
    years--;
  }
  return years < 0 ? null : years;
}

String? _dateOrYear(ImdbDate? d) => switch (d) {
  null => null,
  ImdbDate(:final dateTime?) => dateLabel(dateTime),
  ImdbDate(:final year?) => '$year',
  _ => null,
};

/// "Born Nov 11, 1974 (age 52)", or "Nov 11, 1930 – Mar 4, 2019 (aged 88)"
/// for someone who has died.
String? lifeLabel(ImdbPersonDetails p, {DateTime? now}) {
  final born = _dateOrYear(p.birthDate);
  final died = _dateOrYear(p.deathDate);
  final from = p.birthDate?.dateTime;
  if (died != null) {
    final to = p.deathDate?.dateTime;
    final age = from == null || to == null ? null : _age(from, to);
    return [
      born == null ? 'Died $died' : '$born – $died',
      if (age != null) '(aged $age)',
    ].join(' ');
  }
  if (born == null) return null;
  final age = from == null ? null : _age(from, now ?? DateTime.now());
  return ['Born $born', if (age != null) '(age $age)'].join(' ');
}

/// "Won 1 Oscar", or "Nominated for 2 Emmys"; null without either.
String? prestigeLabel(ImdbPrestigiousAward? a) {
  if (a == null) return null;
  String plural(int n) => n == 1 ? a.name : '${a.name}s';
  if (a.wins > 0) {
    final more = a.nominations - a.wins;
    return 'Won ${a.wins} ${plural(a.wins)}'
        '${more > 0 ? ' of ${a.nominations} nominations' : ''}';
  }
  if (a.nominations > 0) {
    return 'Nominated for ${a.nominations} ${plural(a.nominations)}';
  }
  return null;
}

/// "126 wins & 472 nominations" across all awards bodies.
String? awardsLabel(ImdbPersonDetails p) {
  final wins = p.awardWins ?? 0, noms = p.awardNominations ?? 0;
  if (wins == 0 && noms == 0) return null;
  String n(int v, String one) =>
      '${groupedCount(v)} ${v == 1 ? one : '${one}s'}';
  return [
    if (wins > 0) n(wins, 'win'),
    if (noms > 0) n(noms, 'nomination'),
  ].join(' & ');
}

/// "1985 – 2025": first and latest dated credits in [credits].
(int, int)? careerSpan(List<ImdbFilmCredit> credits) {
  final years = [for (final c in credits) ?c.year];
  if (years.isEmpty) return null;
  years.sort();
  return (years.first, years.last);
}
