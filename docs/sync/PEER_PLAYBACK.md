# Playing from another device

Uses the trust and compatibility contracts in [sync architecture](ARCHITECTURE.md).

## Moving playback

`lib/sync/move/` moves what plays from one device to another; the design and its
failure rules are in [ECOSYSTEM.md](ECOSYSTEM.md). Everything is a command over
the link. Only the video itself is read over HTTPS, through the same loopback
proxy as any other playback from a device.

| Command | To | Does |
| --- | --- | --- |
| `move.prepare` | target | Opens the item unseen where playback is |
| `move.here` | target | Moves it there |
| `move.drop` | target | Lets go of what was prepared |
| `move.offer` | source | Answers with the media, position, choices and queue |
| `move.commit` | source | Plays on to the held frame, stops, answers where |
| `move.failed` | source | Goes on: it did not start there |
| `move.play` | any | Starts a title there, with nothing to move |

- The source keeps its player until it hears the target play, so it can go on at
  once. Then the remote takes that player's place in one step.
- The offer carries speed, track choices, delays for the same file, the picture's
  settings, the queue and one chosen caption file of up to 512 KiB. Volume and
  sound settings stay. Captions too large for the message are left behind, and
  so are caption files when the target plays its own copy.
- Tracks are described rather than numbered, and matched to what the target finds.
  No path on the source is sent.
- Coming back, a device plays its own finished file, or goes on with its own
  unfinished torrent: the parked one, or one it joins again from what it kept.
- After a move the source serves the file as it does for any peer. A partial
  torrent has its own owner for that, so the closing player does not end it.
  `lib/sync/stay_awake.dart` keeps the source from sleeping while it is read.
  Android can still stop an app that is out of sight.

`tool/move_lab` moves playback between two real processes and times it.

## Media identity

Playback from a device builds its URL through `peerFileForOffer`. A finished
file carries a version, enforced as If-Match on every read; a partial one is
bound to its torrent's hash. A buffered-media lease keeps an owner of the source's
engine and storage of its own. Discarding a player read closes its upstream
request, so abandoned probes and seeks do not compete with current ones. Readers
are counted before a lease is prepared, so it cannot expire under one.

## Peer playback recovery

The media relay resumes interrupted responses at the next unsent byte, validating
Content-Range and file size while retaining the original file version/torrent
binding. No-progress reads have a five-second idle deadline and a ten-second
outage retry budget. Every retry resolves the latest peer address. Fully consumed
HTTPS clients return to a bounded idle pool (four per peer); cancellation or an
incomplete response discards that connection. Compatibility is still probed for
every operation. Unpairing closes active and idle peer connections.

A player watchdog detects ten seconds without playback progress while playing,
independently of mpv error callbacks. Pauses, completions, seeks and source
changes reset it. Recovery shows Reconnecting/Waiting for video, retries the
exact peer for up to twenty seconds (four seconds per attempt, exponential
backoff), checks up to three other peer offers with bounded waits, and finally
uses a local file/download or opens the original torrent and file index on this
device. Local torrent recovery still needs usable metadata and swarm peers.

Position is captured before stopping native playback. An outstanding seek target
cannot be overwritten by late pre-seek position events. Speed, volume, audio
preferences and current captions intent survive recovery, including sidecar text
and a pause or caption change made since. Closing playback, switching items
or disposing the player cancels late reconnects and prevents fallback work from
opening an obsolete item. A copy prepared for a move is pinned until playback has
moved, so one that fails starts nothing else here.
