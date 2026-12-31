import 'summary.dart';

/// Filmography roles a viewer browses. Self, archive footage, thanks and
/// soundtrack credits are left out: for a talk-show regular they would
/// bury the work under hundreds of appearances.
const personCreditCategories = [
  'actor',
  'actress',
  'director',
  'writer',
  'creator',
  'producer',
];

const _filmCreditFields = '''
category { id text } title { ...SentorrTitleSummary }
   ... on Cast { characters { name } episodeCredits(first: 0) { total yearRange { year endYear } } }
   ... on Crew { jobs { text } episodeCredits(first: 0) { total yearRange { year endYear } } }''';

const personDetailsQuery =
    r'''
query SentorrPerson($id: ID!, $first: Int!, $categories: [ID!]) {
 name(id: $id) {
  id nameText { text } primaryImage { url width height }
  bio { text { plainText } }
  birthDate { dateComponents { year month day } } birthLocation { text }
  deathDate { dateComponents { year month day } } deathLocation { text }
  height { displayableProperty { value { plainText } } }
  primaryProfessions { category { text } }
  meterRanking { currentRank }
  nickNames { text }
  prestigiousAwardSummary { wins nominations award { text } }
  awardWins: awardNominations(first: 0, filter: { wins: WINS_ONLY }) { total }
  awardNominations(first: 0) { total }
  knownFor(first: 12) { edges { node {
   credit { title { ...SentorrTitleSummary } }
   summary { principalCategory { text } principalCharacters { name } }
  } } }
  images(first: $first) { total pageInfo { hasNextPage endCursor } edges { node { id url width height } } }
  trivia(first: 6) { edges { node { text { plainText } } } }
  quotes(first: 4) { edges { node { text { plainText } } } }
  credits(first: 250, filter: { categories: $categories }) {
   total pageInfo { hasNextPage endCursor } edges { node {
   ''' +
    _filmCreditFields +
    r'''
  } } }
 }
}
''' +
    titleSummaryFragment;

/// The rest of a filmography; the profile brings its first page.
const personCreditsQuery =
    r'''
query SentorrPersonCredits($id: ID!, $first: Int!, $after: ID, $categories: [ID!]) {
 name(id: $id) {
  credits(first: $first, after: $after, filter: { categories: $categories }) {
   total pageInfo { hasNextPage endCursor } edges { node {
   ''' +
    _filmCreditFields +
    r'''
  } } }
 }
}
''' +
    titleSummaryFragment;

const personImagesQuery = r'''
query SentorrPersonImages($id: ID!, $first: Int!, $after: ID) {
 name(id: $id) { images(first: $first, after: $after) {
  total pageInfo { hasNextPage endCursor } edges { node { id url width height } }
 } }
}
''';

/// The episodes of one series a person worked on, newest first. A person
/// with several roles in it has a credit for each.
const personEpisodesQuery =
    r'''
query SentorrPersonEpisodes($id: ID!, $series: ID!, $first: Int!, $categories: [ID!]) {
 name(id: $id) {
  credits(first: 10, filter: { categories: $categories, titles: [$series] }) {
   edges { node {
    ... on Cast { episodeCredits(first: $first) { total edges { node { ...Episode } } } }
    ... on Crew { episodeCredits(first: $first) { total edges { node { ...Episode } } } }
   } }
  }
 }
}
fragment Episode on Credit {
 title {
  ...SentorrTitleSummary
  releaseDate { year month day }
  series { episodeNumber { seasonNumber episodeNumber } }
 }
}
''' +
    titleSummaryFragment;
