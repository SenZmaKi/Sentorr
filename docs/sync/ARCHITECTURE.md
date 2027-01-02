# Device sync and streaming

Google Drive sync lives in `lib/backup/` and shares user-state capture and
merge with LAN peers through `lib/sync/user_state.dart`. See also
[playing from another device](PEER_PLAYBACK.md) and
[download integrity](../downloads/integrity.md).

## Shape

Local-first, with no Sentorr server. Devices pair once, find each other over
mDNS (`_sentorr._tcp`), and talk HTTPS directly. There are no accounts, and
nobody else holds anyone's history.

| Piece | Code |
| --- | --- |
| Identity, pinned TLS certificates | `lib/sync/identity.dart` |
| Paired devices, saved in `state/devices.json` | `lib/sync/devices.dart`, `repository.dart`, `models.dart` |
| Numeric-comparison pairing | `lib/sync/pairing.dart`, `pairing_code.dart` |
| Server, client, mDNS | `lib/sync/server.dart`, `client.dart`, `discovery.dart` |
| State sync and peer libraries | `lib/sync/peers.dart`, `payload.dart`, `shared_library.dart`, `elsewhere.dart` |
| Other devices' downloads in the UI | `elsewhere_button.dart` in `lib/ui/components/`; `elsewhere_section.dart`, `elsewhere_row.dart` in `lib/ui/pages/downloads/` |
| Streaming a peer's file | `lib/sync/media_proxy.dart`, `PeerFile` in `lib/player/stream/offline_source.dart` |
| Wiring | `lib/sync/service.dart`; started from `lib/app/bootstrap.dart` |
| UI | Settings → Sync & backup (`devices_section.dart`, `pairing_sheet.dart`) |

## What syncs

The whole state is small, so each sync sends all of it. Both sides merge with
functions that give the same result in any order and when repeated. Upgraded
records use Lamport revisions (`lib/shared/state_clock.dart`) rather than device
wall clocks to order changes. Every local change advances past all observed
revisions; concurrent ties have deterministic content winners, with a removal
winning over a record at the same revision. The logical high-water mark is persisted even when records are pruned. Wall timestamps remain for display
and the 90-day removal retention policy of the history and followed series. Legacy records without revisions retain
their timestamp ordering until updated.

- **Watch history.** This reuses the backup's `WatchSnapshot.merge`: each item
  keeps its latest revision, and removals are remembered for
  90 days so a device that was away can't bring them back. Titles taken off
  Continue watching travel in the optional `hidden` list (key and revision, the
  later one winning): one stays off the shelf until its progress has a newer
  revision. Older versions ignore the field, so the format version is unchanged.
- **Followed series.** `FollowedSnapshot.merge` (`lib/following/snapshot.dart`)
  keeps the furthest episode reached, separately the furthest `baseline`, and
  the latest `notify` / `notified` choice (separate `notifyRevision` / `notifiedRevision` counters). An unfollow is remembered
  for 90 days, or until the series is watched or followed again. Merged records
  retain flattened, deduplicated original contributions so a removal received
  later can discard obsolete progress regardless of three-device merge order.
  A local playback update acknowledges the merged progress as a new event.
  The baseline is the latest episode aired when a series was followed. It only
  decides what counts as new for alerts and automatic downloads; it is never
  progress. A series only followed is written with the baseline in `season` and
  `episode` and `manual: true`, as format 1 did; once watched, those hold the
  progress and `baseline` stands beside them. Format 1 kept one number for both,
  so a `manual` record is read as a baseline with nothing watched. Progress it
  hid is recovered from the original contributions it retained, else from the
  watch history (`lib/following/recovery.dart`), which holds only real playback.
  Recovery keeps the record's revision, so devices agree on the result, and
  never touches a record that already has progress.
- **Media lists.** List status, rewatches and removals travel through the
  same merge path for LAN and Drive. The latest change to a title wins. Rewatches
  are kept as times (`rewatchedAt`) and joined, so devices apart add theirs up;
  the plain `rewatches` count from format 1 stays beside them. Removals are kept
  for good, unlike those of the history and followed series. Watch history includes both resume position
  and media duration. Drive pulls at launch, on every resume and at the configured
  interval; backgrounding pushes dirty state. Immutable Drive snapshots preserve
  concurrent writers before compacting the snapshots each writer observed.
- **Smart download dismissals.** Titles removed from smart downloads, so no
  device picks them again. `DismissalsSnapshot.merge`
  (`lib/smart_downloads/dismissals.dart`) is a union keeping the newest 500.
  The field is optional in both the sync payload and the backup, so older
  versions ignore it.
- **Stays on each device:** `autoDownload`, settings and the download library.

A sync is one round trip: `POST /v1/sync` carries this device's state and its
library (below), and the answer is the other device's merged state and
library, so both sides learn what the other holds from one call. A device
whose answer has no library is asked with `GET /v1/library`. Syncs run 10 s
after a watch or follow change, 2 s after a download is added, removed,
started, paused or finished (`sharedLibraryShapeProvider`, which ignores bytes
arriving), when a paired device appears or calls in, when the app resumes, and
every 3 minutes. A sync requested while one is running runs once more
afterwards. Pending deadlines keep the earliest request. Unpairing invalidates
in-flight request generations; late results cannot merge or republish peer state.
Library polls are serialized per peer and invalidated by newer syncs. Discovery
loss marks a peer offline; a changed/reappearing address triggers a fresh sync.

## Pairing

Pairing uses numeric comparison, as in Bluetooth, so neither device needs a
camera or a keyboard.

1. The host opens pairing for 5 minutes and announces `pair=1`, or is asked by
   the joiner while it can show the question (see ECOSYSTEM.md, Household).
2. The joiner sends its id, name, certificate and `sha256(nonce)`.
3. The host answers with its own id, name, certificate and nonce. The joiner
   checks that the certificate in the answer is the one TLS presented.
4. The joiner reveals its nonce, and the host checks it against the commitment.
5. Both devices show `code = sha256(fpJoiner, fpHost, nonceJ, nonceH) mod 10⁶`,
   and both viewers confirm. The joiner sends its decision, and the host's
   answer carries the host's.

The joiner commits to its nonce before seeing the host's, so someone in the
middle gets a single 1-in-a-million guess per attempt. Pairing closes after
one attempt, a mismatch, or the timeout. If discovery is blocked, the host
shows its address and the joiner can type it in.

Pairing callers are not authenticated yet, so the host binds the reveal and
confirmation to the address that started, accepts one confirmation per
attempt (a joiner that closes while waiting sends one refusal after it, which
ends the attempt), refuses a certificate TLS cannot load, and reads at most 64 KiB per
step within 20 s, four steps at a time, refusing a start before reading its
body while pairing is closed. A pairing that ends while its save is in
progress is undone rather than trusted.

## Trust and transport

- Each device has a self-signed P-256 certificate. Dart's TLS rejects Ed25519
  certificates. Validity ends before 2050, because basic_utils writes dates
  as UTCTime, and a later date reads as already expired.
- The client pins the peer's SHA-256 certificate fingerprint and presents its
  own certificate. The server only completes handshakes with certificates it
  was told to trust, and still checks on every request that the device is
  paired. Unpairing removes that check, which is why unpairing a device
  immediately cuts it off. The removal takes effect in memory before it is saved, and
  an edit saving meanwhile cannot bring the device back. Paired records whose
  certificate no longer loads are skipped on startup.
- Unpairing removes the device from the whole household. It also sends
  `POST /v1/unpair` with `household`, so the other device drops everyone. It is best effort: a build without the route answers 404, and a
  device that was away is refused with 403 on its next sync and shows that it
  is no longer paired. No format version changes. A joiner that closed pairing
  just as the host accepted sends the same request without `household`, which
  ends only that pairing.
- Requests that time out are aborted, so a late write never reaches the
  peer, and JSON replies are capped (32 MiB; 64 KiB for hello and pairing).
  Exchanges with a revision outside 0..2^53 are refused before merging.
- The server listens on port 47615 when it's free (otherwise any port) and on
  every interface. Callers send `x-sentorr-port`, so the host learns where to
  call back.

## Compatibility before exchange

Discovery and installation identity are independent. Stable and nightly use
separate local state, downloads, credentials and pairing identities, but announce the same `_sentorr._tcp` service. Discovery includes
the channel, and nightly names are labelled. Pairing remains explicit.

Before every sync, library poll, or media GET/HEAD, `PeerClient` sends a
metadata-only `GET /v1/hello` over the existing pinned, mutually authenticated
TLS connection. Both sides declare `application: sentorr`, validation format 1,
protocol 1, channel and the versions of watch (2), following (2), lists (2),
library (2) and media (2). Channel is informational; all required format
versions must match. App release numbers are not used to infer compatibility.

Every data request repeats the declaration in `x-sentorr-compatibility`.
The server validates it before reading the request body or calling any state,
library or media handler. The client rechecks the response declaration before
using received records or forwarding file bytes. The probe runs each time so
restarting a peer into an older or incompatible build cannot reuse stale
compatibility. This adds one small HTTP round trip per operation, including
media range requests, over reused connections.

Missing, malformed or mismatched declarations receive HTTP 426. Legacy builds
without `/v1/hello` are refused before sending state or requesting media. They
remain discoverable/pairable, but participating devices must update. Settings
shows an incompatible-build explanation rather than treating the failure as a
normal offline device. Unknown declarations are never assumed compatible.

A complete sync exchange is decoded and its top-level structure validated before
merging any records. Existing per-record recovery remains in the codecs. Schema
or merge-semantics changes must bump the affected version in
`lib/sync/compatibility.dart`; a new required format must be declared too. This
contract applies to stable-to-stable exchanges as well as cross-channel ones.
Explicit sync still propagates changes and removals across paired installations;
local separation does not undo intentional synchronization.

## Streaming another device's downloads

A device shares its finished downloads whose files are still on disk
(`/v1/library`, and `/v1/media/<imdb id>` with byte ranges).
`MediaFinder` (`lib/media/finder.dart`) is the source lookup used by manual
Download, Play and queued playback. It starts local cache lookup, paired-device
verification and torrent search concurrently, then consumes results in that
order. Local files and downloads in progress also take local priority. A fast
torrent result cannot overtake a pending local or peer check. Choosing a local
or peer source cancels the speculative search. Download review consumes the
same search future, so falling through does not search twice. Explicit torrent
choices bypass source discovery.

`offlineSourceFor` supplies the immediate download-library view, while
`cachedPlaybackProvider` includes retained streams. Peer verification shares
an in-flight refresh and reuses it for two seconds across callers. Refreshes
include paired devices marked offline, with a five-second wait bound.
Candidate offers are probed with authenticated HEAD requests concurrently,
with a three-second wait bound.
Finished files retain priority over partial streams; probes that fail or time
out are skipped. Cancelled launches and replaced player items discard late results. When
Play finds only a peer's copy, the launch dialog asks before using it: it
plays once the auto action countdown (`TorrentSettings.autoActionDelay`) runs
out (or waits for Play with `countDownToPlay` off), and Stream instead
searches for a torrent. The player's own lookup, e.g.
for the next episode, uses a peer's copy without asking. Picking such an
episode in the player's episodes panel goes through the launch instead of
jumping within the queue, so it asks too. mpv
can't pin a self-signed certificate, so `MediaProxy` serves a loopback URL
with a token and forwards each range request over the pinned connection.

Subtitle files beside a finished download come from `/v1/subtitles/<imdb id>`
(`lib/sync/peer_subtitles.dart`) once the video opens. The player keeps them in a
temporary folder until it stops. Devices without the route answer 404 and play
without them, so no format version changes. Partial streams don't offer them.

Active and parked torrent sessions with verified bytes, and retained torrents
whose recorded files still exist, publish separate `streams` offers in the
library. Dormant caches carry `cached: true` and zero advertised buffered bytes
until opened and verified. They are eligible for both playback and copying.
Title metadata is retained with new cache entries; older file-index entries use
watch history to identify their title. Hash-only legacy entries become shareable
when opened again and their file choice is recorded.
A manual launch offers the paired device's partial stream before using torrent results,
with Stream instead as the alternative. Finished peer files take precedence;
among partial offers the most verified bytes wins. The host must remain running.

Partial playback goes through `/v1/buffered/<imdb id>` over the same pinned,
mutually authenticated connection. `x-sentorr-torrent` binds requests to the
offered torrent hash so an older lease cannot serve a newly offered release.
For active playback the host attaches a separate torrent session owner to its
existing engine. For a dormant cache it restores the torrent from retained
metadata and resume data. Both relay the engine's verified byte server. A cache
lease defers eviction and manual clearing of files until the remote session
closes. Offers disappear immediately when cleared; existing readers can finish. Unpairing cuts off finished-file and buffered responses mid-stream. When the
item's offer moves to another file of the same torrent, a new owner serves it
and the old one closes after its readers.
Buffered copies bind If-Match and ETag to torrent hash, file index and length,
including the final verification request. They retain resumable partial files.
The copy prompt explains that missing pieces are fetched on the source device. Missing ranges are downloaded normally;
sparse filesystem bytes are never served. This owner survives closing or parking
the local player, and is released five minutes after its last request completes.
Closing sync releases all remote owners. A vanished offer or wrong hash returns
404. If opening or playing a peer source fails, the player excludes its URL,
checks other peer offers, then falls back to torrent search when none remain.
Replacement playback preserves the last playback position; explicit torrent
choices continue to bypass peer lookup. Partial peer playback uses the demuxer-cache timeline fallback and never
claims the whole file is downloaded. Unfinished library downloads that have not
been opened as torrent streams still only appear as download progress.

## Peer library presentation

`PeerLibrary` (`payload.dart`, built by `sharedLibrary`) carries finished files,
active downloads/copies and stream offers. Reachable devices with ongoing work
or active/parked streams are polled every five seconds. Conditional responses
retain unchanged completed-media objects while updating live progress.

`elsewhereProvider` lists reachable items; `elsewhereOfProvider` prefers a
finished copy, then the furthest progress. Local media takes priority. Download
buttons and the Downloads page expose the source device, progress, playback,
copy and local-download actions. Remote items do not change the local tab counts.

## Copying instead of downloading

When a download is requested, `PeerCopies.offer` (`lib/sync/copies.dart`)
checks reachable paired devices for the requested items that aren't already
here (`downloadable` in `lib/library/notifier.dart`). Each item comes from the
first device that has it, so one season can draw from several devices.
`CopyOffer` (`copy_offer.dart`) puts what it found into words, such as
"Episodes 1–3 and 5 are already on MacBook".

The prompt copies once the auto action countdown runs out; any touch or key
stops it, and `DownloadPreferences.countDown` turns it off.

- **One item** (`ref.download`, e.g. retrying a failed download): the prompt
  offers Copy, Download instead or Cancel. An item's download button already
  names the device, so it offers the copy from its menu instead.
- **A season** (`ref.downloadSeason`): the prompt offers Copy and download
  the rest, Download all or Cancel. The prompt also serves as the season's
  confirmation. Copies start before the season review lists its episodes, so
  episodes being copied are never searched for. Episodes from other seasons
  are never offered.
- **Automatic downloads** copy without asking, through the planner's
  `peerCopyProvider` hook, since there's nobody to ask.

Copies run one at a time and show as `OfflineProgress.copying`, with the
source device's name, wherever downloads show (`copyingProvider`). A copy
writes `<path>.part` in the normal download layout and resumes from that
file's length only when its `.part.json` metadata matches the source device,
file version, size, torrent hash and file index. The source publishes a file
version based on path and filesystem metadata and enforces it using `If-Match`;
the copier verifies ETag and Content-Range, then rechecks the source version
with HEAD before publishing the completed file. Changed sources or unversioned old
partials restart; a changed file offer is rejected. Old devices without file
versions must be updated before copying. When the file is complete it is renamed and
joins the library as a normal entry (`downloadId: copy:<device>:<item>`, with
the peer's release and file index). Deleting it is the same as deleting any
download. Cancelling a copy, or cancelling its season, deletes the partial
file. A failure keeps the partial file so the next attempt resumes it. A source
that sends nothing for two minutes, or more bytes than the offer's size, fails
the copy so the queue moves on. An offer accepted after the item arrived or
started downloading here is skipped.

## Platforms

- macOS declares `NSBonjourServices` and `NSLocalNetworkUsageDescription`. The
  sandbox already had the network server and client entitlements.
- On Android, bonsoir adds the multicast permission and manages its own lock.
- Discovery failures are logged, never thrown, and devices stay reachable by
  address.

## Drive state sync and compatibility

Drive uses immutable `sentorr-backup.json` snapshots in appDataFolder. Downloads
list every matching file (including all pages, duplicate files and the former
`sentorr-nightly-backup.json` name), validate all snapshots, then merge their
contents. Stable and nightly share these snapshots when signed into the same
Google account and configured with the same Drive OAuth application. Legacy
nightly names and multiple snapshots trigger consolidation even when the merged
data is unchanged. An upload publishes its merged snapshot first and removes
only the snapshot ids that writer read. Concurrent publishers retain each other's
new files; later publication compacts the observed files. Failed cleanup is safe
and retried through a later publication. A read that races compaction relists the
files rather than treating missing snapshots as an empty backup.

Background/resume sync pushes dirty state even after a recent successful sync,
and requests/changes during an upload queue a follow-up pass.

Backup bundles emit envelope version 3, declaring the shared watch (2), following
(2) and lists (2) formats from `lib/shared/state_formats.dart`. Bundles declaring
following (1) or lists (1) are still read, and newer ones refused; paired devices
must match exactly, since an older one would write back a format 1 record.
Supported version
1/2 bundles and history-only exports remain readable. Watch-history exports still
emit version 2. Format or merge-rule changes must bump their declared versions;
adding a new required domain must also bump the backup envelope version.

Drive reads validate all declared formats, containers, records and removal
records before exposing any merged data. Unlike recovery-oriented file imports,
Drive refuses snapshots with records that its codecs would silently skip. An
unsupported or malformed snapshot stops the whole sync: no local merges,
uploads or remote deletion. A failed read invalidates prior upload eligibility.
Older builds that cannot read envelope version 3 refuse it instead of discarding
its metadata; update those participating devices. Different app releases and
channels with supported formats interoperate. Local autoDownload preferences
remain per-device, including within contribution metadata.

The new Drive implementation uses documented [file creation/upload](https://developers.google.com/workspace/drive/api/guides/manage-uploads)
and file deletion rather than relying on an unchecked conditional PATCH.
Concurrency and transport are tested with adapters and loopback devices; live
Google Drive and separate physical-device validation remain outstanding.

## Shared coordination

`lib/sync/coordinator.dart` owns earliest-deadline scheduling, periodic timers,
serialized runs and coalesced follow-ups. `UserStateSync.listen` registers the
watch, follow and list change subscriptions for both transports. LAN keeps one
coordinator for broadcast scheduling and one per peer, so different peers can
exchange concurrently. Unpairing disposes that peer's coordinator; existing
request generations still guard late network results. Drive uses one coordinator
and keeps its sign-in, errors, dirty-state policy and configured interval in
`BackupNotifier`. The coordinator does not choose when idle changes should sync.
Library polling and transport retries remain in their respective adapters.
