# Downloads, streaming and following

The app owns download policy; `packages/torrent_stream` owns native delivery.
See the [queue API](README.md) and [integrity and recovery](integrity.md).

## One torrent engine

Streaming and downloading are one domain. A single long-lived isolate owns a
single libtorrent session, the loopback media server and every torrent handle.
The binding has process-wide registries, so no other isolate makes native calls.

- A torrent is added once per info hash. Callers hold it as **owners** (a
  download, a stream, ...). It leaves the session when its last owner releases it.
- Each owner states which files it **wants** downloaded in full. The torrent
  downloads the union at normal priority; nothing else is fetched.
- A **stream** attaches to a torrent's file and serves it over loopback HTTP.
  Its piece scheduler raises priority and sets deadlines just ahead of each
  read, then returns pieces to their base priority. Playing a file that is
  downloading only adds deadlines; closing the stream returns to plain downloading.
- **Storage** has a rank: temporary < retained (stream cache) < kept (download).
  An owner with higher-ranked storage moves the torrent there (`moveStorage`),
  so downloading what is being watched reuses every piece already fetched.
- Pausing is per owner; a torrent pauses only when every owner pauses it, so
  an attached stream always runs.

`packages/torrent_stream` owns the engine and stays free of Sentorr concepts.
Policy (download queue, seeding, cache retention, pausing downloads while
watching) lives in the app on the main isolate, driven by engine snapshots.

## Downloads versus the stream cache

| | Stream cache | Downloads |
| --- | --- | --- |
| Owner | App, evicted oldest first | User; automatic ones make room once watched |
| Budget | Space for watched torrents (10 GB) | Space for downloads (50 GB), copies included |
| Location | `cache/streams/<infohash>` or the chosen torrent folder | Downloads folder, readable names |
| Layout | Torrent's own paths | `Series/Season 01/Series S01E03.ext`, `Movie (Year)/Movie (Year).ext` |
| Cleared by | Storage → clear | Deleting the download |

`lib/library/` maps IMDb ids (movie or episode) to downloads: download id,
file index, release and path. Buttons, the player and auto-download read it
instead of scanning the disk. Completed downloads play as local files; one in
progress streams from its own torrent.

### Space budgets

Budgets, not free disk space, decide what fits. The stream cache measures its
folders and evicts the least recently watched until they fit; the playing torrent
counts at its file's full size and stays, and one too big for the budget on its own
is deleted once playback releases it. Zero keeps nothing.

`lib/library/budget.dart` counts each download and copy at its full size from when
it is queued. To make room it deletes watched automatic downloads oldest first, and
for anything but a smart pick, unwatched smart picks. The viewer's own downloads
are never deleted: when that isn't enough they are asked to raise the budget, while
series downloads become reviews and smart downloads pause as over budget.

Streamed-only files in a season pack can share a physical folder with saved
episodes. The per-file stream journal counts those files toward the cache
budget and allows eviction without deleting saved downloads. Sharing a folder
does not make streamed-only episodes permanent downloads.

## Settings

- **Network** (shared by streams and downloads, one session): download and upload
  limits, connections, uTP, DHT, LSD, UPnP, NAT-PMP.
- **Streaming**: read-ahead, piece memory, timeouts, space for watched torrents.
- **Downloads**: folder, space for downloads, simultaneous downloads, pause downloads while watching
  (on), seeding (off / until ratio and time / always) and simultaneous seeds.
- **Following**: auto-download default (off / series I turn on / every series I
  follow), episodes kept per auto-downloading series (0 keeps all, the default).

## Following and auto-download

Following stays the single tracking concept: watching an episode follows its
series, and a Follow button follows or unfollows manually. Each followed series
has notify and auto-download switches; auto-download defaults from settings.

When auto-download is on, every aired episode after the furthest one watched
downloads, oldest first, whether or not the viewer is caught up (up to 20 per
check). A series followed without watching counts its latest aired episode as
reached, so only episodes airing after it was followed download. Only exact
torrent matches download automatically; others wait under "Needs your choice"
on the Downloads page until downloaded or dismissed. Episodes the viewer
dismisses, cancels or deletes are left out for good, on this device, until they
download them (`lib/following/auto_download_skips.dart`). A notification says
when an episode is on disk, replacing that series' new-episode notice. An episode whose download fails is tried again
after 30 minutes, doubling up to 12 hours, preferring another torrent
(`lib/following/auto_download_retries.dart`).

Checks run with the new-episode check (a minute after start, then every three
hours) and at once when a series' switch or the settings default turns on.
Code: `lib/following/auto_downloads.dart`, `lib/following/due_episodes.dart`.
