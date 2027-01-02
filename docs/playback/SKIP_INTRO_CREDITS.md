# Skipping intros and credits

`lib/skip/` finds an item's intro, recap and credits; the player offers a
Skip intro button, starts the next episode once the credits roll, and marks
the segments on the seek bar. The
native smoke check and recorded experiment findings are in
[tool/intro_lab](../../tool/intro_lab/README.md).

## Sources

The viewer drags them into order and switches them in Settings → Playback →
Intros and credits. The default trusts the release's own chapters, then
measurements on the viewer's file, then IntroDB, then TheIntroDB. On a
sample of 120 popular-series episodes IntroDB had timestamps for 112 and
TheIntroDB for 49, though TheIntroDB lists more titles (2026-12-13).

| Source | Finds | How |
| --- | --- | --- |
| File chapters | Intro, recap, credits, post-credits | mpv's `chapter-list`, matched by name: Intro, Opening, OP, Opening credits → intro; Ending, ED, Outro, Credits → credits; Recap, Previously; Post-credits, Mid-credits, After credits, Stinger → post-credits (`detect/chapters.dart`). Credits and scenes may alternate; all are kept. A chapter runs to the next one. |
| Episode audio | Intro, credits | The opening (first third, at most 10 min) and ending (last 8 min) are decoded with the bundled FFmpeg (`detect/ffmpeg_audio.dart`, an `amovie` filter graph on a background isolate) and fingerprinted (`detect/chromaprint.dart`). Shared segments with other episodes of the season are clustered (`detect/season_match.dart`). |
| Credits frames | Credits | Near the end, the playing player's frame is captured every 5 s of video with an asynchronous `screenshot-raw` on a separate mpv client (`screenshots.dart`). A run of ≥ 20 s of near-colourless frames marks the credits (`detect/frames.dart`). |
| IntroDB | Intro, recap, credits, post-credits | `GET api.introdb.app/segments` by IMDb series id, season and episode (`introdb.dart`). Contains data from IntroDB (introdb.app), available under the ODbL. |
| TheIntroDB | Intro, recap, credits | `GET api.theintrodb.org/v4/media?details=true` by TMDB id (`theintrodb.dart`); previews are ignored. It reads season and episode in the numbering of the id it is given, and ignores `tvdb_episode_id` when reading. IMDb and TMDB number many anime and some older series differently (Demon Slayer IMDb S3 is TMDB S4; Futurama IMDb S10E6 is TMDB S7E19), so the playing item's own IMDb id is mapped through TMDB `/find` to the series id and TMDB's numbering (`lib/tmdb/`). On 236 sampled episodes, IMDb numbers sent with either id were empty or another episode's timestamps for 60 of the 228 TheIntroDB had, all where the numbering differs; the per-episode mapping reaches the episode TMDB links to that IMDb id. An episode TMDB cannot place is skipped rather than guessed. Credits starting in the first half of the matched release are ignored as opening credits. Mappings are kept for good in `cache/metadata/tmdb_ids.json` and merged by union with paired devices. Hidden without the `TMDB_READ_ACCESS_TOKEN` define. |

`resolve.dart` picks each segment from the most trusted enabled source that
found it. Credits from video that start up to 5 minutes before the audio match
extend it backwards, because audio starts late when a show's credits music
changes between episodes. Frames never say where credits end, so credits from
video take the end of the audio match when there is one.

## Behaviour

- The first episode of a season played with nothing cached has nothing to
  compare with, so its intro plays without a button. Its fingerprints are
  saved, and every later episode, in any order, is matched against them.
- Intros, recaps and credits with more of the episode after them each have an
  auto-skip setting; only intros are on by default. Auto-skip counts down on
  the button (default 3 s, paused with playback), whichever source found the
  segment. The button is a pill on the same backdrop
  as the seek bar's time bubble (`controlSurface`).
- Segments show on the seek bar as gaps in the track at their bounds, and the
  hover bubble names them ("Intro · 2:31").
- With credits known, Up next appears at their start and the next episode
  starts after a 10 s countdown drawn as Play now's fill. Late detection or
  seeking into credits starts a fresh countdown so it can still be dismissed.
  Seeking within credits also restarts it. Early advancement waits
  while Up next is hidden (compact layouts, mini player or an open panel);
  compact layouts and the mini player offer to cancel over the last 12 s.
  With the sleep timer on End of video the card says so and never counts down.
  Without credits it keeps the previous timing (30 s before the end). Auto-play next off shows
  the card without a countdown and ends on the end screen.
- When more of the episode follows the credits, nothing counts down over them:
  a Skip credits button jumps to where it resumes, and Up next waits for the
  closing seconds. That is a known mid- or post-credits scene, or credits that
  end at least 15 s before the file does (`resumesAfterCredits`). What follows
  may be only a next-episode preview; it is played rather than guessed at.
- An intro or recap is offered once per item: skipping or choosing to watch it
  hides the button until the next item. Skip credits is offered on every roll,
  but a roll already skipped or chosen to watch does not count down again.

## Data and limits

- `cache/metadata/skip.json` keeps, per `seriesId/season`, each episode's
  opening and ending fingerprints and the segments measured for it: at most
  60 seasons and 8 episodes each, least recently used dropped first. It is not
  synced yet.
- Cached timestamps and the current episode's fingerprints belong to the
  opened file/torrent. A different cut is analysed again; other episodes'
  fingerprints remain available for comparison. Older cache entries without
  a file identity are remeasured when replayed.
- Audio is decoded only once the bytes for a window are downloaded (a
  partial torrent reads as silence) and only from this device's pieces or
  files, never a paired device's stream.
- Measured on macOS: two 10-minute openings decode in about 3.3 s; frame
  capture every 3 s dropped 0–2 displayed frames in 4 minutes. Windows,
  Linux and Android use the same code but have not been measured.
- Credits found only from frames have no known end, so a scene after them is
  missed unless the chapters, IntroDB or the season's shared audio reveal it.
- Colourful animated endings are only found by audio, so the first episode
  played of such a show keeps the 30 s Up next timing.

## Trying it out

```sh
flutter run -d macos --dart-define-from-file=dart_defines.local.json
```

1. Settings → Storage → Cache → Clear intro and credits data → **Clear** to start from nothing.
2. Stream two episodes of one season, e.g. Devil May Cry (2025) S1E1 then
   S1E2. Press **D** in the player for Stats for Nerds: the *Intros and
   credits* section shows each source's progress and what is in use.
3. The first episode only fingerprints its opening (shown once its first
   10 minutes are downloaded); IntroDB or the file's chapters may still offer
   a button. The second
   compares with it: Skip intro counts down 3 s, about 2:25 into S1E2.
4. To test credits, seek to the start of the last 8 minutes (about 22:00 in
   a 30-minute episode) and let it play. Ending audio waits until that whole
   window has downloaded, so seeking straight to the credits skips it; frame
   sampling starts at once. Up next appears when the credits start and
   counts down 10 s.
5. For credits found from frames, use live action with black credit cards,
   e.g. Midnight Mass (2021): seek to about 56:00 in S1E2; its credits start
   about 59:55.

6. For file chapters, play an anime MKV with named chapters (many fansub
   releases name them Opening and Ending): the *File chapters* row lists them.

Debug builds log discoveries under `sentorr.skip` at FINE. Failures and
fallback reasons are logged at INFO in release builds too.
