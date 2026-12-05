# Torrent playback integration

Sentorr uses the shared `TorrentEngine` in `packages/torrent_stream` for both
streaming and downloads. The [package README](../../packages/torrent_stream/README.md)
owns the public API, native worker, verified byte delivery and HTTP contracts.
The app owns source discovery, file choice, player policy and cache retention.

## Ownership and data flow

```mermaid
flowchart LR
  discovery["Torrent resolver"] -->|"release + HTTP metadata"| playback["TorrentPlayback"]
  playback -->|"file selection + owner"| engine["Shared TorrentEngine"]
  downloads["Download queue"] -->|"download owner"| engine
  engine -->|"verified loopback HTTP"| adapter["MediaKitTorrentAdapter"]
  adapter --> player["MediaKit / mpv"]
```

- `lib/app/` creates the engine and wires its lifetime and settings.
- `lib/torrents/` searches, ranks and fetches bounded `.torrent` metadata,
  validating its expected info hash. See [resolution](TORRENT_RESOLUTION.md).
- `lib/player/stream/` owns per-item stream sessions, explicit file selection,
  local/download/peer sources and the MediaKit adapter.
- `lib/downloads/` holds download owners on that same engine. Closing a stream
  releases its owner; it does not cancel a download sharing the torrent.
- `lib/player/stream/torrent_cache.dart` owns retained-stream storage policy.

One native worker owns the engine's session and handles. App-level services must
not create competing native runtimes. Storage promotion reuses already fetched
pieces when a stream becomes a kept download; see
[downloads architecture](../downloads/ARCHITECTURE.md).

## Player contract

Create the stream session before asynchronous acquisition so cancellation can
close it while opening. Choose the requested movie or episode explicitly; the
largest file is not a safe TV selector. Prepare the selected file, configure
MediaKit, then open the loopback endpoint. Stop player reads before releasing
the endpoint. Guard asynchronous results against item changes and disposal.

`MediaKitTorrentAdapter` configures mpv buffering from `StreamingSettings`.
Its HTTP timeout must exceed the engine's piece wait. A seek cancels obsolete
engine demands through `prepareSeek` before asking the player to seek.
Transfer pause and player pause are independent.

Verified bytes and selected-file progress describe transfer availability.
MediaKit supplies duration, position, buffering and decoded playback readiness.
An HTTP endpoint being ready does not mean a frame has decoded. The
[downloaded timeline](../downloaded-timeline.md) combines these signals without
claiming unverified or sparse file bytes are playable.

## Preparation and reuse

The title page's `mediaTorrentPrefetchProvider` starts a cancellable metadata
search for its current Play target. Play consumes the same result or in-flight
lookup. Leaving the page, changing the target or changing preferences cancels
unclaimed work. Local and saved-release choices retain their own paths.

Once a release is selected, `PreparedStreams` can fetch HTTP metadata, open the
session, select its file and warm verified opening pieces during launch review.
It never creates a media player. Playback claims the same session, even while
preparation is in flight. Replacement, cancellation and expiry close unclaimed
work. `ParkedStreams` separately retains a recent session for reuse with an idle
expiry. Their implementations own the exact lifetimes.

`NextTorrentWarmup` starts searching four minutes before the queued episode
ends and begins preparation in the final 90 seconds. Only an exact match is
prepared; paused playback, unknown duration and items already available locally
or on a peer are skipped. Queue changes and disposal cancel stale work. The
prepared next-item session expires after five minutes if unclaimed. This does
not open another player or download the whole episode.

## Trackers and private sources

`lib/torrents/trackers.dart` supplies bundled public defaults without a startup
list request. The engine preserves provider trackers and deduplicates URLs.
Metadata marked private skips public defaults. A fresh magnet cannot reveal
its private flag before metadata arrives; Sentorr's normal public-source path
fetches metadata over HTTP. Generic engine consumers choose their own defaults.

## Verification

Run `flutter test test/player test/torrents` and the package's native tests for
changed integration paths. Use [hidden player checks](../../tool/player/README.md)
for native playback and the [performance harness](../../tool/performance/README.md)
for measurements. [Integrity checks](../testing/download-integrity.md) exercise
real playback failure and repaired local files.

The [streaming lab](../../tool/streaming_lab/README.md) and
[codec lab](../../tool/codec_lab/VALIDATION.md) retain controlled evidence and
platform limits. Loopback seeds and local fixtures do not establish public-swarm
latency or codec support on untested devices.
