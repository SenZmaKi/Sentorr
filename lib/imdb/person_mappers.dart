import 'package:logging/logging.dart';

import 'mappers.dart';
import 'models.dart';

final _log = Logger('sentorr.imdb');

List<String> _texts(Object? connection, [String key = 'plainText']) =>
    array(object(connection)?['edges'])
        .map((e) => object(object(object(e)!['node'])!['text'])?[key])
        .whereType<String>()
        .where((t) => t.trim().isNotEmpty)
        .toList();

ImdbFilmCredit? _filmCredit(Json j) {
  final t = title(object(j['title'])!);
  // Like title pages, a filmography lists only what can be watched.
  if (!t.isWatchable) return null;
  final role = object(j['category'])!;
  final episodeCredits = object(j['episodeCredits']);
  final episodes = episodeCredits?['total'] as int?;
  final years = object(episodeCredits?['yearRange']);
  return ImdbFilmCredit(
    title: t,
    categoryId: role['id'] as String,
    category: role['text'] as String,
    characters: array(j['characters'])
        .map((c) => object(c)!['name'] as String)
        .toList(),
    jobs: array(j['jobs']).map((c) => object(c)!['text'] as String).toList(),
    episodeCount: episodes == null || episodes == 0 ? null : episodes,
    episodeYears: years?['year'] is int
        ? (years!['year'] as int, years['endYear'] as int?)
        : null,
  );
}

/// One page of a filmography. A record that cannot be read is left out
/// rather than taking the rest with it.
ImdbPage<ImdbFilmCredit> filmCredits(Object? value) {
  final result = page<ImdbFilmCredit?>(value, (node) {
    try {
      return _filmCredit(node);
    } catch (error) {
      _log.info('Left out a credit IMDb sent in an unexpected shape: $error');
      return null;
    }
  });
  return ImdbPage(
    items: result.items.nonNulls.toList(),
    nextCursor: result.nextCursor,
    total: result.total,
  );
}

/// The episodes in every credit a person has on one series, once each, and
/// how many there are in the largest of them.
ImdbPage<ImdbEpisode> creditedEpisodes(Object? credits) {
  final byId = <String, ImdbEpisode>{};
  var total = 0;
  for (final edge in array(object(credits)?['edges'])) {
    final credited = object(object(object(edge)!['node'])!['episodeCredits']);
    final count = credited?['total'] as int? ?? 0;
    if (count > total) total = count;
    for (final e in array(credited?['edges'])) {
      final found = episode(object(object(object(e)!['node'])!['title'])!);
      byId[found.title.id] = found;
    }
  }
  return ImdbPage(
    items: byId.values.toList(),
    total: total > byId.length ? total : byId.length,
  );
}

/// A profile, section by section: one that [failed] (by its field) or does
/// not read is named in [ImdbPersonDetails.missing] and left empty.
ImdbPersonDetails person(Json j, {Set<String> failed = const {}}) {
  final missing = {
    for (final s in PersonSection.values)
      if (s.fields.any((f) => failed.contains(f) && j[f] == null)) s,
  };
  T section<T>(PersonSection section, T Function() read, T none) {
    if (missing.contains(section)) return none;
    try {
      return read();
    } catch (error, stack) {
      _log.warning("A person's ${section.label} did not read", error, stack);
      missing.add(section);
      return none;
    }
  }

  final award = section(PersonSection.awards, () {
    final a = object(j['prestigiousAwardSummary']);
    return a == null
        ? null
        : ImdbPrestigiousAward(
            name: object(a['award'])!['text'] as String,
            wins: a['wins'] as int? ?? 0,
            nominations: a['nominations'] as int? ?? 0,
          );
  }, null);
  final images = section(
    PersonSection.photos,
    () => j['images'] == null ? null : page(j['images'], (n) => image(n)!),
    null,
  );
  final credits = section(
    PersonSection.filmography,
    () => j['credits'] == null ? null : filmCredits(j['credits']),
    null,
  );
  return ImdbPersonDetails(
    id: j['id'] as String,
    name: object(j['nameText'])!['text'] as String,
    image: image(j['primaryImage']),
    bio: section(
      PersonSection.biography,
      () => object(object(j['bio'])?['text'])?['plainText'] as String?,
      null,
    ),
    birthDate: date(object(j['birthDate'])?['dateComponents']),
    birthPlace: object(j['birthLocation'])?['text'] as String?,
    deathDate: date(object(j['deathDate'])?['dateComponents']),
    deathPlace: object(j['deathLocation'])?['text'] as String?,
    height:
        object(
              object(object(j['height'])?['displayableProperty'])?['value'],
            )?['plainText']
            as String?,
    meterRank: object(j['meterRanking'])?['currentRank'] as int?,
    prestigiousAward: award,
    awardWins: object(j['awardWins'])?['total'] as int?,
    awardNominations: object(j['awardNominations'])?['total'] as int?,
    imageTotal: images?.total,
    imagesCursor: images?.nextCursor,
    creditTotal: credits?.total,
    creditsCursor: credits?.nextCursor,
    professions: array(j['primaryProfessions'])
        .map((p) => object(object(p)!['category'])!['text'] as String)
        .toList(),
    nicknames: array(j['nickNames'])
        .map((n) => object(n)!['text'] as String)
        .toList(),
    knownFor: section(PersonSection.knownFor, () => _knownFor(j), const []),
    credits: ImdbFilmCredit.newestFirst(credits?.items ?? const []),
    images: images?.items ?? const [],
    trivia: section(PersonSection.trivia, () => _texts(j['trivia']), const []),
    quotes: section(PersonSection.quotes, () => _texts(j['quotes']), const []),
    missing: missing,
  );
}

List<ImdbKnownFor> _knownFor(Json j) => [
  for (final e in array(object(j['knownFor'])?['edges']))
    if (object(object(e)!['node']) case final node?)
      if (title(object(object(node['credit'])!['title'])!) case final t
          when t.isWatchable)
        ImdbKnownFor(
          title: t,
          category:
              object(object(node['summary'])?['principalCategory'])?['text']
                  as String?,
          characters: array(object(node['summary'])?['principalCharacters'])
              .map((c) => object(c)!['name'] as String)
              .toList(),
        ),
];
