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
  images(first: $first) { total edges { node { id url width height } } }
  trivia(first: 6) { edges { node { text { plainText } } } }
  quotes(first: 4) { edges { node { text { plainText } } } }
  credits(first: 250, filter: { categories: $categories }) { total edges { node {
   category { id text } title { ...SentorrTitleSummary }
   ... on Cast { characters { name } episodeCredits(first: 0) { total yearRange { year endYear } } }
   ... on Crew { jobs { text } episodeCredits(first: 0) { total yearRange { year endYear } } }
  } } }
 }
}
''' +
    titleSummaryFragment;
