import 'numbering.dart';

String normalizeAnimeTitle(String title) =>
    title.toLowerCase().replaceAll(RegExp(r'[^\p{L}\p{N}]', unicode: true), '');

class AnimeProfile {
  const AnimeProfile(
    this.titles,
    this.numbering, {
    this.seasonTitles = const {},
  });
  final List<String> titles;
  final AnimeNumberingStrategy numbering;

  /// These aliases explicitly identify an installment, so bare episode 03 can
  /// mean season 4 episode 3 without also admitting season 1 episode 3.
  final Map<int, List<String>> seasonTitles;
}

/// Curated identities and reviewed numbering spans, not a genre-wide guess.
/// AoT's final two specials have multiple release cuts; stop before them.
const animeProfiles = <String, AnimeProfile>{
  'tt0388629': AnimeProfile(['One Piece'], DirectNumbering()),
  'tt0409591': AnimeProfile(['Naruto'], DirectNumbering()),
  'tt0988824': AnimeProfile([
    'Naruto Shippuden',
    'Naruto Shippuuden',
  ], DirectNumbering()),
  'tt0877057': AnimeProfile(['Death Note'], DirectNumbering()),
  'tt2560140': AnimeProfile(
    ['Attack on Titan', 'Shingeki no Kyojin'],
    MappedNumbering({1: 25, 2: 12, 3: 22, 4: 28}),
    seasonTitles: {
      4: [
        'Shingeki no Kyojin The Final Season',
        'Attack on Titan The Final Season',
      ],
    },
  ),
  'tt5626028': AnimeProfile([
    'My Hero Academia',
    'Boku no Hero Academia',
  ], MappedNumbering({1: 13, 2: 25, 3: 25, 4: 25})),
};
