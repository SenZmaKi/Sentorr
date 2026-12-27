# Anime release compatibility

The adapter expands Nyaa release matching while IMDb keeps ownership of the
catalog, episode labels, watch history and sync identity. No AniList API or
account is involved. It runs automatically in the app and in
`TorrentRepository.defaults`.

## Numbering equivalence, not anime classification

The implementation uses two strategies under one adapter:

- **Direct numbering:** a reviewed title with one regular IMDb season can use
  `S01E03` or bare `03`. This applies equally to a seasonal anime with one season
  and a continuous show. A newly appearing second season disables this bare
  number assumption; season-based alias searches remain available.
- **Mapped numbering:** reviewed season lengths connect season-relative numbers
  to absolute numbers. AoT `S04E03` maps to `62`; MHA `S04E03` maps to `66`.
  Each preceding season is paged through IMDb and its positive numbered episodes
  must exactly match the reviewed span. Missing, duplicate or changed numbering
  disables the translation. Episode zero never shifts the offset.

The supported profiles are deliberately curated:

| Title | IMDb ID | Strategy / reviewed coverage |
| --- | --- | --- |
| One Piece | tt0388629 | Direct, season 1 |
| Naruto | tt0409591 | Direct, season 1 |
| Naruto: Shippuden | tt0988824 | Direct, season 1 |
| Death Note | tt0877057 | Direct, season 1 |
| Attack on Titan | tt2560140 | Mapped: S1 1–25, S2 1–12, S3 1–22, S4 1–28 |
| My Hero Academia | tt5626028 | Mapped: S1 1–13, S2–S4 1–25 |

AoT's finale specials and split cuts need separate verification, so bare-number
translation stops before them. Unreviewed seasons retain normal season-based
matching. Animation genre alone never enables a numbering guess.

## Discovery and playback

1. Validate the selected IMDb episode ID and its season/episode numbers.
2. Search normal season forms and accepted title aliases, then the verified
   bare-number vocabulary. Merge both sets by info hash. A successful season
   search does not suppress compatible absolute releases.
3. A title alias that explicitly identifies an installment can also use local
   numbers. For AoT S4, `The Final Season - 03` and `The Final Season - 62` can
   both qualify. Plain `Shingeki no Kyojin - 03` cannot mean S4E3.
4. If individual searches find nothing, search for explicit episode ranges
   containing the release episode number. A vague `Complete` label is insufficient.
5. Keep the accepted numbering interpretation on the release. Video and subtitle
   selection, prepared streams, downloads, cached playback and saved/paired JSON
   use it. An absolute batch must select `62`, not an unrelated bare `03`.
   Explicit season labels must still match IMDb; dual labels such as
   `S04E03(E62)` must agree. Movies, specials and combined-episode files cannot
   substitute for the requested regular episode.

Matching uses Anitomy, exact normalized title aliases, explicit ranges and
language evidence. A translated subtitle category does not establish audio
language. Resolver preferences still control batch eligibility. Individual search
failures are logged and do not discard candidates already found in another
numbering form; a total source failure remains visible as a source failure.

Implementation is split into profiles, numbering validation, release matching,
and the persisted episode mapping under `lib/torrents/anime/`. There is no
separate user-facing anime mode.

## Read-only live checks

Arguments are IMDb series ID, episode number, then optional season (default 1):

```sh
dart run tool/torrents/check_anime_adapter.dart tt0388629 1122
dart run tool/torrents/check_anime_adapter.dart tt0409591 137
dart run tool/torrents/check_anime_adapter.dart tt0988824 137
dart run tool/torrents/check_anime_adapter.dart tt0877057 3
dart run tool/torrents/check_anime_adapter.dart tt2560140 3 4
dart run tool/torrents/check_anime_adapter.dart tt5626028 3 4
```

The command locates the IMDb episode, validates adaptation and prints matching
Nyaa releases. It does not start torrent transfers. An empty result exits with
status 2; a failed check exits with status 1. Counts and seeders change.

## Evidence and limits

On 2026-12-27, live searches found AoT S4E3 in season, absolute-62 and
installment-local-03 formats, and MHA S4E3 in season and absolute-66 formats.
Metadata-only checks also verified info hashes and selected the correct video
from real AoT and MHA torrents in both season and absolute formats. No video
payload was downloaded. Death Note exercised direct numbering for a one-season
seasonal title. IMDb's
MHA season 2 includes an episode-zero recap; excluding it produces 66 instead
of the incorrect 67 from adding record totals.

Offline coverage includes direct and mapped matching, pagination, episode zero,
metadata drift, scoped installment titles, contradictory labels, batch selection,
video and subtitle identity, persisted mapping, partial source failure and
preserving both numbering families. Existing playback, library and sync
regressions are also checked. This establishes discovery and file identity;
video buffering, decoding and actual playback have not been live-tested here.
