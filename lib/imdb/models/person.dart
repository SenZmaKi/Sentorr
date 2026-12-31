import 'common.dart';
import 'title.dart';

/// One title in a person's filmography, in one role. A person who acted in
/// and produced a title has a credit for each.
class ImdbFilmCredit {
  ImdbFilmCredit({
    required this.title,
    required this.categoryId,
    required this.category,
    List<String> characters = const [],
    List<String> jobs = const [],
    this.episodeCount,
    this.episodeYears,
    this.moreEpisodes = false,
  }) : characters = List.unmodifiable(characters),
       jobs = List.unmodifiable(jobs);
  final ImdbTitle title;
  final String categoryId;
  final String category;
  final List<String> characters;

  /// Crew detail, e.g. "executive producer".
  final List<String> jobs;

  /// Series only: episodes the person appears in, when IMDb counts them.
  final int? episodeCount;

  /// [episodeCount] is of one of several roles, whose episodes may differ.
  final bool moreEpisodes;

  /// Series only: the years of their own episodes, e.g. a guest spot in
  /// 1991 on a series that began in 1985.
  final (int, int?)? episodeYears;

  /// When they worked on it: their first episode's year for a series,
  /// else the title's release year. Null for announced titles.
  int? get year => episodeYears?.$1 ?? title.releaseYear;

  /// Newest first by when they worked on it (a series by their own
  /// episodes), keeping IMDb's order within a year. Announced titles
  /// without a year follow the dated work rather than burying it.
  static List<ImdbFilmCredit> newestFirst(List<ImdbFilmCredit> listed) {
    int year(int i) => listed[i].year ?? -1;
    final order = [for (var i = 0; i < listed.length; i++) i]
      ..sort((a, b) {
        final by = year(b).compareTo(year(a));
        return by != 0 ? by : a.compareTo(b);
      });
    return [for (final i in order) listed[i]];
  }
}

/// A title the person is best known for, with the role that made it.
class ImdbKnownFor {
  ImdbKnownFor({
    required this.title,
    this.category,
    List<String> characters = const [],
  }) : characters = List.unmodifiable(characters);
  final ImdbTitle title;
  final String? category;
  final List<String> characters;
}

/// The award a person is most recognized by, e.g. 1 Oscar win of 7
/// nominations.
class ImdbPrestigiousAward {
  const ImdbPrestigiousAward({
    required this.name,
    required this.wins,
    required this.nominations,
  });
  final String name;
  final int wins;
  final int nominations;
}

/// The parts of a profile that load on their own: one IMDb could not give
/// leaves the others readable.
enum PersonSection {
  biography('biography', {'bio'}),
  awards('awards', {
    'prestigiousAwardSummary',
    'awardWins',
    'awardNominations',
  }),
  knownFor('best known work', {'knownFor'}),
  filmography('filmography', {'credits'}),
  photos('photos', {'images'}),
  trivia('trivia', {'trivia'}),
  quotes('quotes', {'quotes'});

  const PersonSection(this.label, this.fields);
  final String label;

  /// Its fields in the person query.
  final Set<String> fields;
}

class ImdbPersonDetails {
  ImdbPersonDetails({
    required this.id,
    required this.name,
    this.image,
    this.bio,
    this.birthDate,
    this.birthPlace,
    this.deathDate,
    this.deathPlace,
    this.height,
    this.meterRank,
    this.prestigiousAward,
    this.awardWins,
    this.awardNominations,
    this.imageTotal,
    this.imagesCursor,
    this.creditTotal,
    this.creditsCursor,
    this.missing = const {},
    List<String> professions = const [],
    List<String> nicknames = const [],
    List<ImdbKnownFor> knownFor = const [],
    List<ImdbFilmCredit> credits = const [],
    List<ImdbImage> images = const [],
    List<String> trivia = const [],
    List<String> quotes = const [],
  }) : professions = List.unmodifiable(professions),
       nicknames = List.unmodifiable(nicknames),
       knownFor = List.unmodifiable(knownFor),
       credits = List.unmodifiable(credits),
       images = List.unmodifiable(images),
       trivia = List.unmodifiable(trivia),
       quotes = List.unmodifiable(quotes);
  final String id;
  final String name;
  final ImdbImage? image;
  final String? bio;
  final ImdbDate? birthDate;
  final String? birthPlace;
  final ImdbDate? deathDate;
  final String? deathPlace;

  /// IMDb's own wording, e.g. "6′ (1.83 m)".
  final String? height;

  /// STARmeter popularity rank; 1 is the most viewed.
  final int? meterRank;
  final ImdbPrestigiousAward? prestigiousAward;
  final int? awardWins;
  final int? awardNominations;

  /// All photos IMDb has, of which [images] is the first page.
  final int? imageTotal;

  /// Where the photos after [images] start; null when these are all.
  final String? imagesCursor;

  /// All credits IMDb has in the roles asked for, watchable or not, of
  /// which [credits] come from the first page.
  final int? creditTotal;
  final String? creditsCursor;

  /// Sections that could not be read this time.
  final Set<PersonSection> missing;
  final List<String> professions;
  final List<String> nicknames;
  final List<ImdbKnownFor> knownFor;

  /// Watchable titles only, newest first.
  final List<ImdbFilmCredit> credits;
  final List<ImdbImage> images;
  final List<String> trivia;
  final List<String> quotes;
}
