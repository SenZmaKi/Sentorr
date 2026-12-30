# Download integrity and recovery

New torrent downloads flush native disk writes and force a piece hash recheck
before first entering seeding/completed state. A failed check leaves missing
bytes in the queue to download again; a verification error leaves a failed
record rather than promoting a byte-count-only completion. Byte counts alone no
longer make an active download available as a finished local file.

Before publishing a peer copy, the receiver looks for the torrent's metadata:
first the download record's own `.torrent` bytes, then the info dictionary
libtorrent keeps in the title folder's `.<infohash>.resume` state, and only
then the network. With metadata it rechecks the receiving `.part` file against
the selected torrent file; check failures retain the partial for retry and do
not publish it. Without any (offline, never downloaded here) the copy is
accepted on the pinned peer transfer contract and joins the library unverified,
for the background audit to check later. Checking a `.part` restores the
title folder's resume state afterwards so the partial never remaps the torrent.
For multi-file v1 torrents, missing adjacent boundary-piece bytes can prevent
full verification even when the selected file itself arrived intact.

Reported local playback failures automatically check the selected file against
its torrent pieces, including data in the middle and end. The error screen shows
checking, then distinguishes valid data, confirmed damage, inconclusive and
unavailable verification. Confirmed damage and inconclusive boundary pieces
offer Recover missing pieces, which is safe either way: it keeps valid data and
downloads only pieces that fail. Valid data retains playback retry without a
redundant download; unavailable verification (no metadata locally or online, or
an engine error) offers Retry verification. Multi-file boundary uncertainty is
not labelled confirmed corruption. Leaving the screen discards late UI results.
Recovery retains existing payload, replaces stale completion with a fresh queue
record for the same torrent and file, and downloads missing pieces. The MP4
and Matroska header checks remain only quick clues for fallback errors without
a library entry. Checks and recovery use metadata already on the device first,
so they work offline for anything downloaded here. Recovery and checks use the
torrent's save folder (the title folder for episodes) and its relative file
name, matching the original download and its resume state.

Library entries record `verifiedAt` once a full check passes: when the queue
finishes a download (it hashes before completing), when a peer copy is checked,
or when a manual or playback check finds the file intact. The library audit
(`lib/library/integrity_audit.dart`) checks the rest, one at a time and only
while nothing plays, starting a minute after launch: downloads finished before
verification existed and copies received unverified. Confirmed damage is
recovered automatically; inconclusive or unavailable results are left until
the next reconnection. Torrents still downloading are skipped so two native
sessions never hash and write the same files; a manual or playback check of
one is refused as unavailable until its download finishes or is cancelled; a
paused one may resume writing at any time. All
checks are serialized, and recovery re-confirms the library still holds the
same file before replacing its download.

Verification sessions only hash local data: DHT, local discovery, UPnP and
NAT-PMP stay off and they listen on loopback, while any tracker their torrent
announces to goes through the viewer's proxy and network interface. Resume
files are only named from valid info hashes, never a peer-supplied string.

Users can also run the same check proactively through Verify download in the
completed-download menu or the Downloads row's verify action. This includes
completed peer copies. The adaptive verification dialog identifies the item,
shows verification progress, and offers recovery only for confirmed damage or
retry for unavailable verification. Closing the dialog discards late UI results;
the underlying check still finishes and closes its native engine.

Verification respects file mappings restored from resume data: renaming an
already-mapped path to itself is skipped, since native storage can reject it
with File exists. Unexpected verification failures log their stage and stack
rather than being silently presented as connection failures. A failed full
piece check plus a zeroed/truncated MP4 header or a missing Matroska EBML header
confirms damage even when absent neighbouring files would otherwise make
boundaries ambiguous. Native flushes and rechecks fail only after five minutes
without any checking progress in the session, rather than after a fixed total,
so very large files on slow disks can finish.

See [integration checks](../testing/download-integrity.md) for native prerequisites
and repeatable verification.
