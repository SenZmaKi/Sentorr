# Downloads usability audit

39 findings: **4 broken, 23 painful, 11 annoying, 1 polish.** 37 findings are confirmed by reading the implementation. D17 and D30 require a running-app check. No app launch or tests executed; existing tests and download/integrity architecture were inspected. The ongoing collection/group-download work is excluded. The previously reported issues in the audit brief are excluded.

Five most worth fixing:

- **D1** — Cancelling a season prevents a subsequently requested individual episode from queueing.
- **D5** — Retrying a failed transfer discards the partial download before a viable replacement is secured.
- **D13** — A confirmed delete while playing is invisible and can happen much later.
- **D33** — Verification instructs users to pause a download, then refuses the paused torrent.
- **D23** — Smart copy controls cannot keep or cancel the copy they are displayed on.

## Starting, reviewing and retrying downloads

### D1 — An individual episode cannot be downloaded again after cancelling its season (broken)

- **Steps:** Start a season, cancel it from Ongoing, then go to its title page and Download a single episode. Confirm its review. Repeat after a restart.
- **Happens:** The episode is rejected as belonging to a cancelled season. The user can request the whole season again to clear the cancellation, which is a much larger action than intended.
- **Expected:** A new explicit individual download should supersede the previous cancellation for that episode.
- **Cause:** `lib/ui/shared/download_actions.dart:225` (`cancelSeason`) calls `cancelBatch`; `lib/downloads/batches.dart:22` persists the cancelled batch and `lib/downloads/queue.dart:112` refuses jobs carrying it. `lib/library/download_review.dart:151-169` calls `startBatch` for a season but gives individual reviews a non-null cancellation token. `lib/library/planner_enqueue.dart:17-24` clears the cancelled batch only for a manual request with no token, and lines 108-110 attach the same season batch ID to individual jobs. The flag survives restart (`lib/downloads/repository.dart:69-74`). The queue test at `test/downloads/queue_test.dart:563` explicitly clears the flag before retrying, so it does not exercise the individual review route. The review file is concurrently being edited for collections, but the individual token and queue rejection are independent of that work.
- **Confidence:** confirmed by reading.
- **Fix direction (M):** distinguish cancelling an existing generation of season work from refusing a fresh individual request. Preserve rejection of late work from the cancelled generation.

### D2 — A season's alternate-quality pack can be presented as an exact match for the remaining episodes (painful)

- **Steps:** Review a season where the first episode finds a pack at a different resolution from preferences. Inspect the subsequent episodes; change the first episode's pick and inspect them again.
- **Happens:** Subsequent entries say they are ready from the season torrent, even though the shared candidate compromises on quality. Changing the first pick does not change the already assigned shared choices. A user who corrects the conspicuous warning still downloads the previous quality for the rest.
- **Expected:** All affected rows communicate the actual compromise, with a clear opportunity to apply a replacement pack to the remaining eligible episodes.
- **Cause:** `lib/library/download_review.dart:302-322` (`_searchAll`, `_packFor`) copies a previous candidate regardless of its match concerns; `lib/library/review_models.dart:71,118-128` (`status`, `sharing`, `choose`) marks shared rows ready and stores each choice independently. `lib/ui/pages/download_review/review_row.dart:230-243` differentiates exact and close rows, but shared rows bypass the close status. No metadata file validation occurs until `planner_enqueue.dart:62-81`. This uses the shared review mechanism, including a file currently being edited for collections; the finding concerns season review.
- **Confidence:** confirmed by reading.
- **Fix direction (M):** carry match concerns with inherited picks and explicitly offer to replace other inherited picks when choosing another pack.

### D3 — A season cannot exclude an individual successfully matched episode from its review (annoying)

- **Steps:** Start a season download, then decide one of the matched episodes is unnecessary (for example, a recap or an episode already watched elsewhere).
- **Happens:** Skip appears only for a missing torrent. Opening a ready episode offers torrent choice and Done. The user must queue it and separately cancel it, or cancel the review and request episodes one by one.
- **Expected:** Remove any episode from the proposed download before confirming, while retaining the existing Undo behavior.
- **Cause:** `lib/ui/pages/download_review/review_row.dart:118-138` (`ReviewRow.build`) gates Skip on `e.blocking`; `lib/library/review_models.dart:86` defines blocking as missing. The underlying `skip` method already accepts any entry (`lib/library/download_review.dart:124`).
- **Confidence:** confirmed by reading.
- **Fix direction (S):** expose skip for all selectable batch entries.

### D4 — A user cannot restore the original search title after supplying a custom one (annoying)

- **Steps:** In a miss or torrent picker edit the search title, search, then change the text back to the original series/movie title and submit.
- **Happens:** The search continues with the previous custom title. The text field displays the original title while the underlying search uses the old override.
- **Expected:** Submitting the original title clears the override.
- **Cause:** `lib/ui/pages/download_review/review_entry.dart:75-77` (`_search`) converts the default title to null. `lib/library/review_models.dart:107-115` (`startSearch`) interprets null as keep the previous override, which is consumed by `lib/library/download_review.dart:334-338` (`_searchOne`).
- **Confidence:** confirmed by reading.
- **Fix direction (S):** distinguish clearing the override from retrying with the same override.

### D5 — Try again deletes partial data before a replacement download is secured (painful)

- **Steps:** Download a large file until it fails (e.g. storage error after 8 GB). Free space, press Try again, and accept the same torrent or another one. Alternatively retry a temporarily disconnected transfer from its failed row.
- **Happens:** Even with the exact same torrent available, the partial file and possibly its resume data are removed. If metadata fetching or enqueueing fails, the old failed entry is also gone. There is no resume-existing-data choice on the failed row.
- **Expected:** Retry the existing job and preserve its verified pieces, with a separate explicit change-source action that only replaces data when necessary.
- **Cause:** `lib/ui/pages/downloads/download_row.dart:117-127` and `lib/ui/components/download_button.dart:145-155` (`_actions`) route retry to a new review. `lib/library/planner.dart:140-145` (`_downloadItem`) removes the failed entry before preparing/queueing the pick. `lib/library/library_files.dart:19-35` deletes its file/resume. The queue has a resume path for failed jobs (`lib/downloads/queue.dart:147-162`), but the UI uses it for paused jobs only. The planner's alternate-source behavior is documented; destructive retry of the same source remains a concrete cost.
- **Confidence:** confirmed by reading.
- **Fix direction (M):** provide a data-preserving retry, and confirm source replacement when it abandons existing pieces.

### D6 — Confirming a reviewed torrent can silently download a different release (painful)

- **Steps:** In a movie, episode or season review deliberately choose a particular release (size, language in name, quality), then confirm. Arrange for its metadata/file selection to fail while another candidate is available.
- **Happens:** The planner may queue another candidate, possibly a different resolution, without another choice or a visible changed-pick message. The row subsequently names the film/episode only, so the discrepancy is hard to discover until playback, file size or quality surprises the user.
- **Expected:** Notify the viewer of the actual substituted release and ask before materially changing a manually confirmed choice.
- **Cause:** `lib/library/season_download.dart:154-158` (`queuePick`) calls the planner with the selected candidate; `lib/library/planner.dart:239-287` (`_queueFirstWorking`, `_untried`) logs failure and chooses an alternative, with exact-only filtering limited to automatic origins. `lib/ui/pages/downloads/download_row.dart:35-47,197-242` never renders the release. The fallback for incomplete packs is deliberate (`season_download.dart:151-153`). This applies to ordinary reviewed picks irrespective of collection work.
- **Confidence:** confirmed by reading.
- **Fix direction (M):** carry explicit choice intent and surface a fallback decision for materially different releases; show the actual release in transfer details.

### D7 — After confirmation, individual preparation is a count with no identifiable item or cancel control (painful)

- **Steps:** Enable review, press Download on a single movie, confirm, then open Downloads while metadata is slow. Repeat with several individual requests or with review disabled during a slow search.
- **Happens:** Only “Finding torrents for N more” appears. The row does not exist until the planner queues it, and the title's Preparing button is disabled. The count also covers confirmed metadata preparation, rather than solely torrent search. A user cannot cancel an individual preparing job from either surface. Lookups for cached or paired files are not included in this count at all.
- **Expected:** See which item is being searched/prepared, and cancel it while it is pending.
- **Cause:** `lib/ui/pages/downloads/downloads_page.dart:68-82,134-137` (`build`) reads only planning count and existing library/copy entries; `ongoing_tab.dart:61-69` renders the generic label. `lib/ui/components/download_button.dart:71` disables Planning. `lib/library/download_review.dart:144,163-179,211-219` closes the modal before queueing and has cancellation internals, but no individual pending row action. `lib/library/notifier.dart:160-161,223-225` tracks separate lookup state.
- **Confidence:** confirmed by reading.
- **Fix direction (M):** model pending requests as named, cancellable rows across lookup, review, metadata and enqueue stages.

### D8 — Closing the season review can leave its paired copies downloading (painful)

- **Steps:** Download a season with some episodes available on a reachable paired device. Choose to copy them and download the rest. Dismiss the torrent review while it is searching or after seeing the proposed torrents.
- **Happens:** The copies were started before the review opened and continue. The review's Cancel or Back only cancels its search; the user may think the entire season request was abandoned.
- **Expected:** Clearly communicate that the copy portion is already underway, or confirm the entire combined request before starting either portion.
- **Cause:** `lib/ui/shared/download_actions.dart:110-136` (`downloadSeason`) starts `copies.start` ahead of `reviewSeason`; `lib/ui/pages/download_review/review_host.dart:43-44` cancels only the review, and `lib/library/download_review.dart:195-202` does not cancel copies. The explicit season-wide cancel action does handle copies (`download_actions.dart:208-213`), but is a separate operation.
- **Confidence:** confirmed by reading.
- **Fix direction (M):** associate the copy and review work with one request and give cancellation a clear scope.

### D9 — The review countdown can still run when the user has already started interacting (annoying)

- **Steps:** While a season is still finding torrents, scroll the review list or move focus with the TV remote; stop on a row to read it and wait for the last result. On desktop hover to read a release without clicking.
- **Happens:** The countdown starts when the review finally becomes exact. Earlier scrolls, pointer-downs and key events are ignored by `_interrupt` unless a countdown is already running; hover is never handled. The dialog may disappear while the user is reading.
- **Expected:** Interaction with a review should opt out of automatic confirmation for that review; the download can still be confirmed explicitly.
- **Cause:** `lib/ui/pages/download_review/review_dialog.dart:76-103` (`_sync`, `_interrupt`, `_engage`) only sets `_spent` if already counting or an entry action calls `_engage`; lines 130-139 only listen to pointer-down, pointer-signal and key events. The class comment at lines 18-22 promises any touch, scroll or key stops countdown. Keyboard propagation and hover timing need device testing.
- **Confidence:** confirmed by reading for interaction before the countdown starts.
- **Fix direction (S):** remember deliberate interaction from first display and ensure focus navigation reaches the interruption handler.

### D31 — Cancel download can delete a file that finished while the confirmation was open (painful)

- **Steps:** On an almost-finished movie, press Cancel download, wait for it to complete verification and move to Complete, then confirm the original dialog.
- **Happens:** The warning still refers to the partly downloaded file; confirming deletes the now fully downloaded movie. If the item was replaced while a delete confirmation was open, the action also resolves the current entry by ID, potentially removing the replacement.
- **Expected:** Revalidate the file identity and state at confirmation time. If it completed, ask about deleting the finished file with the updated consequence.
- **Cause:** `lib/ui/shared/download_actions.dart:250-261,276-292` (`cancelDownload`, `deleteDownload`) awaits a static confirmation and then calls `remove(entry.id)`. `lib/library/notifier.dart:70-77` resolves the latest entry by ID instead of the captured file/version; the same-file protection in `removeEntries` only protects the snapshot taken after that dialog. `lib/ui/components/confirm_dialog.dart:18-54` has no live status. Season cancellation separately recomputes unfinished entries, so this finding concerns individual actions.
- **Confidence:** confirmed by reading.
- **Fix direction (S):** validate the captured entry and re-confirm when completion changed the consequence; pass the captured identity to cleanup.

### D39 — Removing a failed transfer immediately deletes its accumulated data (painful)

- **Steps:** A large download fails close to completion. On the failed row, accidentally press the trailing X instead of Retry. On the title-page download menu, choose Remove.
- **Happens:** The record and any partial file are deleted immediately, with no confirmation or undo even if the transfer contains many gigabytes of valid data. An in-progress transfer's Cancel action asks before deleting the partial data, so failing makes the same data less protected.
- **Expected:** Confirm removal when a failed transfer has partial data worth preserving, or offer an undo before deletion.
- **Cause:** `lib/ui/pages/downloads/download_row.dart:117-127` (`_actions`) and `lib/ui/components/download_button.dart:145-155` pass `finished: false` to `deleteDownload`. `lib/ui/shared/download_actions.dart:276-292` only confirms when `finished` is true. `lib/library/notifier.dart:103-126` and `lib/library/library_files.dart:19-35` perform actual cleanup, including the partial payload. The queue's failed state can retain bytes (`lib/downloads/engine_operations.dart:173-210`).
- **Confidence:** confirmed by reading.
- **Fix direction (S):** make confirmation depend on whether removal discards data, rather than whether the transfer is complete.

## Ongoing transfers, queue and progress

### D10 — Queued rows do not explain why they are waiting (painful)

- **Steps:** Fill both download slots, start another download, then watch a stream; also try an auto-downloaded episode offline or on mobile data with automatic downloads restricted. Open Ongoing.
- **Happens:** All get the same “Queued” status. The user cannot tell whether pausing another job would help, whether playback must close, or whether Wi-Fi is required. A new download may be at the top of the screen even though older jobs run first.
- **Expected:** State the hold reason and sensible next action. Show slot/queue context for a slot wait.
- **Cause:** `lib/downloads/slots.dart:27-75` (`_reconcile`) distinguishes watched streams, foreground priority, background holds and available slots, but publishes only `queued`; `lib/downloads/background_hold.dart:21-32` computes hold reason. `lib/ui/pages/downloads/download_row.dart:161-165` renders a generic status. `lib/library/notifier.dart:56-58` prepends new library entries while queue insertion appends (`lib/downloads/queue.dart:116-123`). Smart has more informative status text (`smart_tab.dart:70-83`), but ordinary automatic episode rows do not.
- **Confidence:** confirmed by reading.
- **Fix direction (M):** publish the reason and waiting position from queue reconciliation and render it with the row.

### D11 — One seedless torrent can hold an active slot indefinitely (painful)

- **Steps:** With two slots, start two torrents whose metadata is available but no peers deliver pieces. Queue a third healthy torrent, leave the app open for hours.
- **Happens:** The first two remain Downloading/Waiting for peers and the third remains Queued. The transfer timeout applies to preparation, not to this stalled transfer. No stall-based failure or slot yield is implemented. The user can manually pause the stalled jobs, but may not know this is needed.
- **Expected:** Make a sustained stall distinct from active progress and let a healthy waiting job run while stalled ones periodically retry.
- **Cause:** `lib/downloads/slots.dart:53-75` (`_reconcile`) allocates in queue order with no rate/last-progress check; `lib/downloads/engine_operations.dart:52-98` only treats engine errors and verification as state transitions, and `lib/downloads/queue.dart:26` sets a preparation timeout. `lib/ui/pages/downloads/download_row.dart:240-241` substitutes “Waiting for peers” for unavailable ETA. Queue ordering is intentional in `docs/downloads/README.md`.
- **Confidence:** confirmed by reading for metadata-resolved jobs with zero pieces and no engine error.
- **Fix direction (M):** track sustained zero progress separately, and allow slot rotation with transparent retry policy.

### D12 — During completion verification the row looks like a stalled 100% transfer (annoying)

- **Steps:** Download a multi-GB file until it reaches 100%; keep watching the row while the forced disk verification runs.
- **Happens:** It can show “Downloading 100%”, zero speed and “Waiting for peers” although the actual work is disk hashing. The row provides no reason for the delay. The same file may take minutes to hash.
- **Expected:** A Verifying stage with appropriate progress or an indeterminate indicator and the existing responsive cancel/pause controls.
- **Cause:** `lib/downloads/engine_operations.dart:78-85,108-168` (`_tick`, `_verifyCompletion`) starts asynchronous verification without a differentiated status. `lib/ui/pages/downloads/download_row.dart:171-175,240-241` derives its text from transfer progress and speed. `docs/downloads/integrity.md` and `test/downloads/completion_commands_test.dart:55-85` confirm verification precedes completion and commands remain responsive.
- **Confidence:** confirmed by reading.
- **Fix direction (S):** expose verification-in-flight as a stage distinct from fetching, without changing the queue's responsive verification design.

### D13 — Delete while playing or serving another device is silent and can take effect much later (painful)

- **Steps:** Play a local download or stream it to a paired device. Switch to Downloads and confirm Delete. Return later, or quit before the other device stops reading.
- **Happens:** The entry still looks completely normal after confirmation. There is no pending-deletion indicator or undo; it vanishes once the reader stops. If the process quits first, the deletion intent is forgotten. A user who believes deletion failed can continue using or attempt to keep a file that is scheduled to disappear.
- **Expected:** Show “Deletes when playback/copy finishes”, allow cancelling the pending action, and preserve the intent across restart if necessary.
- **Cause:** `lib/library/notifier.dart:99-102` (`removeEntries`) defers on `fileInUse`, which checks local playback/shared torrent/peer readers (`lib/library/file_use.dart:13-35`). `lib/library/deferred_removals.dart:29-43,46-72` stores waiting requests in memory and clears on dispose. `lib/ui/shared/download_actions.dart:276-292` returns no feedback and `download_row.dart:35-47` never observes deferred removals. Existing `test/library/removal_test.dart:155` deliberately checks deferral rather than unsafe deletion.
- **Confidence:** confirmed by reading.
- **Fix direction (M):** expose pending deletion and its reason as part of library state, with cancel-deletion and restart handling.

### D14 — Failed pause, resume, cancel and delete commands show only a generic error (annoying)

> **Correction on review:** uncaught failures are not silent. `ErrorReports.install()` (`lib/app/bootstrap.dart:131`) shows them as an "Unexpected error" toast. What remains is that the toast does not name the action or item, the row shows no working state, and an engine hold failure in `_hold` is only logged. Read the "no feedback" wording below with that in mind.

- **Steps:** Pause or delete a transfer whose files cannot be released (e.g. engine failure), or attempt to delete a finished file in a folder that became read-only. Try again after the action returns.
- **Happens:** There is no command-level feedback on the individual row. It may remain present, change to failed/cancelled, or show a pause despite an engine command failure. The confirmation closes before cleanup, and the asynchronous errors are not caught by a user-visible action handler. A second press is offered even while work is pending.
- **Expected:** Show working state and the concrete failure with a retry path. A pause indicator should represent a successfully applied hold or an explicit pending action.
- **Cause:** `lib/ui/shared/download_actions.dart:235-292` (`cancelDownload`, `pauseDownload`, `resumeDownload`, `deleteDownload`) uses bare futures; compare the season wrappers at lines 175-183,228-230 which call `ErrorReports.report`. `lib/library/notifier.dart:103-130` retains failed cleanup entries and rethrows. `lib/downloads/engine_operations.dart:213-232` (`_hold`) logs and retries an engine hold but the queue already publishes its desired status. `test/library/removal_test.dart:138` confirms retention on release failure.
- **Confidence:** confirmed by reading for missing local error/progress state; runtime global uncaught-error presentation needs checking.
- **Fix direction (M):** wrap individual commands in visible pending/error state, preserving retries and existing cleanup protections.

### D15 — Torrent rates are repeated for every episode of a shared pack (annoying)

- **Steps:** Download two episodes from a season torrent at the same time. Compare their individual displayed rates and ETAs with the actual total transfer speed. Do the same in the Android notification.
- **Happens:** Each active row shows the torrent's entire download/upload rate and peers/seeds, so a 4 MiB/s torrent can appear as 4 MiB/s on both rows and 8 MiB/s in the notification. Each ETA divides that episode's remaining bytes by the full shared rate, which gives an overly optimistic estimate when both are receiving data.
- **Expected:** Use per-file rates when available or identify rates as shared torrent totals; deduplicate aggregate speed.
- **Cause:** `lib/downloads/rules.dart:51-78` (`progressOf`) uses per-file bytes but copies entire torrent rates and counts into each item. `lib/ui/pages/downloads/download_row.dart:204-241` (`_transfer`) uses those stats. `lib/downloads/progress_summary.dart:62` sums all items without deduplicating hash. The queue intentionally shares one engine torrent (`docs/downloads/ARCHITECTURE.md`). No assessment of the concurrently edited season/group header is needed for this finding.
- **Confidence:** confirmed by reading.
- **Fix direction (M):** explicitly represent shared stats, compute aggregate values per active torrent and avoid presenting file ETA as precise when bandwidth is shared.

### D16 — The default tab switches underneath the user when the last transfer finishes (annoying)

- **Steps:** Open Downloads while a download is running, leave the automatically selected Ongoing tab untouched and scroll to inspect it. Let the last local job finish or be removed.
- **Happens:** The whole tab switches to Complete automatically. If nobody explicitly clicked a tab, new work can switch it back. The same scroll view now has a different body; focus and the user's point of interest may be lost. Explicitly selecting the tab prevents the switch.
- **Expected:** Choose the default only on entry, preserve the user's current view afterwards, and indicate the transfer's move to Complete.
- **Cause:** `lib/ui/pages/downloads/downloads_page.dart:39-43,122-129,167-182` (`DownloadsTabNotifier.build`, `DownloadsPage.build`) uses a live default whenever the explicit pick is null. `lib/ui/pages/page_scaffold.dart:24-33` uses one scroll view for the switched content. The default behavior is documented in the page comment.
- **Confidence:** confirmed by reading for tab change; exact scroll/focus behavior needs a run.
- **Fix direction (S):** latch the initial tab at page entry and maintain independent scroll/focus per tab.

### D17 — Completing or removing an earlier row can move keyboard/remote focus onto another item (painful)

- **Steps:** Open Ongoing with many items; focus Pause or Cancel on a row using a keyboard/TV remote. Have an earlier row finish or insert a new download from another surface; press Select again. Repeat with Complete when a newly finished item appears.
- **Happens:** Rows are built positionally without stable keys, although their membership and order change under the user. Flutter can reuse the focused descendant's state for a different item. On desktop/touch the same movement can shift the button under a pointer. Exact focus migration needs reproduction.
- **Expected:** Anchor row focus and interaction to the same download ID and safely move focus when that ID disappears.
- **Cause:** `lib/ui/pages/downloads/download_groups.dart:114-126` (`DownloadRows.build`) constructs unkeyed DownloadRow children; `ongoing_tab.dart:78-84` constructs unkeyed group lists; `downloads_page.dart:88-95` removes completed entries from Ongoing. `lib/ui/components/interactive.dart:87-119` manages focus and dispatches activation to the current callback. Collection-specific changes are excluded; verify against the final group implementation as well.
- **Confidence:** needs a run in the app — observe the focus ring and activated row ID after a preceding row completes, then after new rows prepend, on keyboard and TV.
- **Fix direction (M):** key rows/groups by stable identity, preserve focus across updates and prevent unintended activation after a focused row disappears.

### D32 — A page with only remote or smart downloads can open on an apparently empty tab (annoying)

- **Steps:** On a fresh paired device with nothing downloaded locally, open Downloads while the other device has completed files. Alternatively enable Smart and let it begin transfers, with no regular downloads. Inspect the tab counts while a season search is pending.
- **Happens:** Ongoing is selected with “Nothing downloading” although Complete has remote items, or Smart has active ones. The Complete count remains absent even when remote downloads populate it. Ongoing also omits preparing items from its numeric count, although they affect the default tab.
- **Expected:** Choose a meaningful initial tab based on available contents and distinguish local, remote and pending counts clearly.
- **Cause:** `lib/ui/pages/downloads/downloads_page.dart:102-129` (`build`) uses local ongoing/complete and planning/review state only for `busy` and default choice; `held` is computed separately. Lines 141-147 count only local rows plus reviews. `ongoing_tab.dart:43-56` displays the empty state when remote ongoing and local regular work are absent. Smart is counted separately and never chosen by default. The finding concerns the existing local/remote split and is independent of group collection edits.
- **Confidence:** confirmed by reading.
- **Fix direction (S):** use a consistent tab summary with reachable remote and pending counts, and choose a useful tab on entry.

## Storage, completion and offline playback

### D18 — The space prompt can authorize a download that cannot fit on the actual disk (painful)

- **Steps:** Put the Downloads folder on a drive with 1 GB free, request a 5 GB film and set or raise the app's budget to 50 GB. Or move the folder to a nearly full external volume and retry.
- **Happens:** The app budget check approves the operation. The prompt talks about “Not enough space for downloads” and offers to raise it, but that does not increase available physical space. Failure is deferred to writing pieces, potentially after waiting or deleting automatic content.
- **Expected:** Distinguish the app's space allowance from actual free space on the target volume, and refuse or offer a smaller release when it cannot fit.
- **Cause:** `lib/library/budget.dart:89-135` (`hold`) sums library commitments against `_budget`; there is no target filesystem capacity check. `lib/library/planner_enqueue.dart:82-118` checks budget then queues to a directory. `lib/ui/pages/downloads/budget_prompt.dart:84-114` offers only skip or raise. `docs/downloads/ARCHITECTURE.md` explicitly says budgets, not free disk space, decide what fits. This is a deliberate policy with consequential first-use and external-drive friction.
- **Confidence:** confirmed by reading for no physical-capacity admission check; native disk-full behavior needs a device run.
- **Fix direction (M):** calculate required remaining physical bytes on the actual target volume, report budget and disk constraints independently, and keep safe partial data on ENOSPC.

### D19 — Missing files can still consume the entire download budget (painful)

- **Steps:** Download several movies, delete their files externally to free disk space, leave the library entries in place, then try to download a new movie.
- **Happens:** The missing entries move to failed when the page rebuilds, but their full known size remains reserved. The budget can demand a raise despite the drive being empty. The user must delete each missing record manually to release the allowance.
- **Expected:** Missing, definitively inactive files should release their reserved allocation or be listed separately as needing repair rather than taking space.
- **Cause:** `lib/library/notifier.dart:241-249` (`offlineStateOf`) checks existence and reports missing. `lib/library/budget_usage.dart:38-50` (`entrySize`) returns `entry.bytes` before checking existence, and `lib/library/budget.dart:268-281` counts every entry. Manual entries cannot be evicted automatically. Keeping full-size reservations for live transfers is intentional; counting definitively missing completed files is the issue.
- **Confidence:** confirmed by reading.
- **Fix direction (S):** account inactive missing files separately while retaining reservations for queued/paused transfers and offline volumes where recovery is intended.

### D20 — Copied files show no size and contribute zero to Complete totals (annoying)

- **Steps:** Copy a finished 10 GB movie from another device. Open Complete after copying, or copy several episodes and inspect the season total.
- **Happens:** The row has no transfer facts, and the total can read 0 B despite large files occupying disk. A legacy entry without a queue record behaves similarly.
- **Expected:** Display the recorded or measured file size for every finished file, including copies, and sum it in the totals.
- **Cause:** `lib/sync/copies.dart:96-106,213-224` stores `bytes` on a library entry with a synthetic copy ID and no queue record. `lib/ui/pages/downloads/download_row.dart:198` returns an empty list when `d == null`. `lib/ui/pages/downloads/download_groups.dart:103-104` (`totalBytes`) sums only `v.download?.totalBytes`; `complete_tab.dart:48,104-105` uses it. `lib/library/budget_usage.dart:38-50` already knows how to obtain entry size. The finding is independent of the collection-specific grouping edits in `download_groups.dart`.
- **Confidence:** confirmed by reading.
- **Fix direction (S):** use library size for rows/totals, including a fallback to actual file length when absent.

### D21 — A folder change can keep saving new files to the old location without telling the user (annoying)

- **Steps:** Download an episode from a season pack, leave it sharing or downloading on volume A, change the download folder to volume B, then download another episode from that pack. Open the Complete tab's Open folder action.
- **Happens:** The second episode goes to volume A while the top-level Open folder opens B. The setting explains that existing downloads stay put, but gives no indication that new siblings will also use the old folder. If A is running out of space, this undermines the change.
- **Expected:** Before queueing an item that needs the old directory, disclose its actual destination and allow another release or a safe migration.
- **Cause:** `lib/library/planner_enqueue.dart:171-203` (`_rootFor`, `saveRootFor`) deliberately retains an active same-hash download's root and logs the override. `lib/ui/pages/settings/sections/downloads_section.dart:178-193` (`_FolderTile`) only changes the preference and describes existing files. `lib/ui/pages/downloads/downloads_page.dart:193-194` opens the newly configured root. Shared torrent storage is deliberately one save folder.
- **Confidence:** confirmed by reading.
- **Fix direction (M):** disclose actual destination during review/preparation, with a clear way to resolve an unwanted old-root dependency.

### D22 — A finished-looking file can open a torrent/peer stream when the local file vanished (painful)

- **Steps:** Open Complete with a downloaded movie, remove or unplug its file externally while the screen is idle, then click its artwork on a network with expensive or no data. Also try clicking a visible failed/missing row.
- **Happens:** A row remains stale until a provider-driven rebuild. Playback uses generic item playback, re-resolves the missing local source and may search torrents or play a peer copy. No local-file-specific error or prompt is shown by the row action before network fallback. Offline users may see a torrent search failure for a movie they believed was downloaded.
- **Expected:** A tap on a local download should report the missing local file, offering repair or explicit stream fallback.
- **Cause:** `lib/ui/pages/downloads/download_row.dart:43` always calls `playDownload`; `lib/ui/shared/download_actions.dart:273` delegates to `playItem`. `lib/library/playback.dart:49-88` (`offlineSourceFor`) falls through to peers when state is failed. `lib/media/finder.dart:85-99` subsequently searches torrents. `lib/library/notifier.dart:241-249` performs existence checks only when state is evaluated; `lib/library/integrity_audit.dart:85-99` skips verified entries, so there is no ongoing filesystem monitor. General playback fallback is useful elsewhere, but the local download context implies a stronger offline intent. The relevant local-source branches predate the collection changes in playback.
- **Confidence:** confirmed by reading for fresh resolution of missing file and fallback; verify exact playback UI and stale duration live.
- **Fix direction (M):** preserve the selected offline source intent and offer repair or another source explicitly when it disappears.

### D33 — Verification tells the user to pause the torrent, then still refuses verification (broken)

- **Steps:** Download episodes 1 and 2 from the same season pack. After episode 1 finishes, verify it while episode 2 is downloading. Follow the displayed instruction to pause the remaining download and retry.
- **Happens:** Verification still reports that the torrent is downloading. Pausing the remaining job does not remove it from `activeTorrentHashes`, so the recommended recovery path cannot succeed until that job becomes terminal or finishes.
- **Expected:** Either verify safely after pausing all writing owners, or accurately explain what condition must be met before verification can run.
- **Cause:** `lib/library/integrity.dart:135-146` (`_busy`) returns “Retry verification once its download finishes or is paused”; `lib/library/verification_session.dart:24-27` (`activeTorrentHashes`) includes all nonterminal unfinished jobs, including paused. `lib/ui/shared/verify_download.dart:175-185` only retries the same check. The guard against concurrent writers is deliberate and should be preserved.
- **Confidence:** confirmed by reading.
- **Fix direction (M):** reconcile pause/owner safety with verification eligibility, and give accurate guidance when a paused torrent still cannot be hashed.

### D34 — A missing local entry hides an available paired replacement from Downloads (painful)

- **Steps:** Have the same episode downloaded on two devices. Delete the file externally on this device while the other stays reachable. Open Downloads, then look for the remote copy under Complete.
- **Happens:** The local failed row occupies the item's ID and suppresses the remote finished row, so its direct Copy here and play-from-device controls disappear. The user must discover the generic Try again path, which offers local/peer lookup, or remove the stale record to expose the remote item.
- **Expected:** Present a recoverable paired copy directly on a missing-file row or retain the reachable alternative in Complete.
- **Cause:** `lib/ui/pages/downloads/downloads_page.dart:105-119` (`here`, `held`) suppresses peer entries for all local view IDs, including failed/missing ones. `lib/library/notifier.dart:241-249` classifies missing as failed. `lib/ui/pages/downloads/download_row.dart:117-127` offers only retry/remove; `elsewhere_row.dart:50-57` supplies the direct paired actions on rows that were filtered out. No collection dependency.
- **Confidence:** confirmed by reading.
- **Fix direction (S):** exclude only usable or actively requested local items from peer alternatives, and show Copy here as a recovery choice.

### D35 — Finished downloads have no way to stop sharing a single file or see its remaining sharing requirement (painful)

- **Steps:** Finish a large movie with sharing enabled, then decide you need your upload bandwidth back. Keep another torrent sharing and inspect the film's row. Also wait until a share is queued behind other seeds.
- **Happens:** A running share displays “Downloaded · sharing” and an instantaneous upload rate. A queued share looks just Downloaded. There is no uploaded/target ratio, time remaining or per-download stop-sharing control. Deleting the film or changing global sharing preference is the only ordinary UI path. The setting for Always says it shares until deletion.
- **Expected:** Distinguish sharing, queued sharing and completed sharing; display what remains and let the viewer stop one share while keeping its file.
- **Cause:** `lib/ui/pages/downloads/download_row.dart:100-115,182-185,197-242` (`_actions`, `_status`, `_transfer`) treats finished entries identically except for live rates/status; `lib/downloads/slots.dart:60-75` can make a finished share queued; `lib/downloads/rules.dart:36-46` calculates both limits. `lib/ui/pages/settings/sections/downloads_section.dart:98-118` exposes global policy only. `docs/downloads/README.md` confirms separate seed slots and limited sharing rules.
- **Confidence:** confirmed by reading.
- **Fix direction (M):** expose the sharing lifecycle and a per-job stop-sharing operation that releases its owner without deleting media.

## Smart and automatic downloads

### D23 — Keep and Remove do not control an in-progress smart peer copy (broken)

- **Steps:** Enable smart downloads with a paired device that already has the desired film/episode. While copying is in progress, open Smart and press Keep; or press Remove and confirm.
- **Happens:** Keep does nothing because the item is not in the library yet. Remove records a dismissal, then removes no library entry; the copy continues and publishes a smart entry. There is no Cancel copy button in this row, despite the copy being displayed.
- **Expected:** Keep promotes the in-flight copy to manual ownership. Remove cancels it, discards its partial data and excludes it from future smart selections.
- **Cause:** `lib/ui/pages/downloads/downloads_page.dart:72-85` includes smart copies as rows; `download_row.dart:44-70` chooses smart controls before checking copy status. `lib/smart_downloads/controller.dart:131-142,160-164` (`keep`, `remove`) operate on library entries only. `lib/sync/copies.dart:210-225` adds the library entry and its captured origin only once complete, while `copies.dart:124-141` has the actual cancellation path.
- **Confidence:** confirmed by reading.
- **Fix direction (M):** support promotion and dismissal for pending copies in the copy queue, and ensure the finish path uses current ownership.

### D24 — Keeping a smart file is unavailable for a regular automatic episode, although both can be automatically removed (painful)

- **Steps:** Let a followed series automatically download an episode. Watch it and decide to keep it for rewatching or travel. Inspect its Complete row and title-page download menu.
- **Happens:** The regular automatic episode has the same controls as manual downloads. There is no ownership/automatic indicator or Keep action, so it may be removed by the retention limit or a later budget eviction. Smart downloads get an explicit Keep action. The user cannot distinguish which ordinary Complete rows are protected.
- **Expected:** Identify automatically managed entries and offer Keep wherever they can be automatically deleted.
- **Cause:** `lib/ui/pages/downloads/download_row.dart:44-46` uses Keep only for `LibraryOrigin.smart`; `lib/ui/components/download_button.dart:122-143` offers no Keep on completed entries. `lib/following/auto_downloads.dart:235-249` trims watched series-owned entries and `lib/library/budget.dart:223-241` can evict watched automatic entries. `lib/smart_downloads/controller.dart:131-142` demonstrates promotion to manual ownership for smart entries.
- **Confidence:** confirmed by reading.
- **Fix direction (S):** expose automatic ownership and a common promotion action for series and smart downloads, including live transfers.

### D25 — Auto-download reviews can remain after an episode has already been downloaded elsewhere in the app (broken)

- **Steps:** Let a followed episode appear under Needs your choice, then open its title page and download it there. Return to Downloads and press Choose torrent on the original review row.
- **Happens:** The stale review remains. Choose torrent produces no review because the item is no longer downloadable; Review all can similarly retain stale entries. A normal auto-download check skips items already kept and does not clear the obsolete prompt.
- **Expected:** Remove any outstanding review when the matching item is queued, copied or downloaded from any entry point.
- **Cause:** `lib/ui/pages/downloads/review_section.dart:97-111` (`_review`) removes reviews only for items returned by that local review call. `lib/library/download_review.dart:74-78` returns empty for already held items. `lib/following/auto_downloads.dart:149,159-167` skips kept items before the only normal success removal. `lib/following/auto_download_reviews.dart:43-51` has no library subscription. The ordinary individual review path is independent of collection-specific changes.
- **Confidence:** confirmed by reading.
- **Fix direction (M):** reconcile reviews with current library/copy/planning state and clear them when any entry point resolves the item.

### D26 — Automatic episode ready notifications can wait for seeding to finish (painful)

- **Steps:** Enable automatic episode downloads and default limited sharing, then allow an episode to finish downloading. Leave it seeding; repeat with Always sharing.
- **Happens:** The episode is already playable and appears in Complete but “ready to watch” is emitted only after `completed`, potentially at least 24 hours later, or never for indefinite sharing. The general completion notifier excludes automatic entries.
- **Expected:** Announce verified completion independently of the sharing lifetime, once per episode, as with manual downloads.
- **Cause:** `lib/following/auto_downloads.dart:71-90,256-272` (`start`, `_ready`) gates on `DownloadStatus.completed`. `lib/library/download_alerts.dart:60-77` accepts seeding for manual completion but excludes automatic entries. `lib/downloads/slots.dart:6-20` and `rules.dart:36-46` keep seeding active until both configured limits are met. `docs/downloads/ARCHITECTURE.md` promises a notification when an episode is ready.
- **Confidence:** confirmed by reading.
- **Fix direction (S):** observe the first verified-download transition (`hasFinishedDownloading`), retain notification deduplication.

### D27 — Dismissing an auto-download choice lasts only until restart (annoying)

- **Steps:** Dismiss a recurring Needs your choice entry because you do not want that episode. Quit and relaunch the app, then wait for the next normal auto-download check.
- **Happens:** The dismissed item can reappear. Dismiss offers no explanation of its lifetime or undo. A person dismissing a permanent unwanted episode must repeat the decision after every restart.
- **Expected:** Provide durable dismissal for that episode or clearly label a temporary snooze; allow reversing the decision.
- **Cause:** `lib/following/auto_download_reviews.dart:16-30,48-51` keeps `_dismissed` only in memory; `lib/ui/pages/downloads/review_section.dart:76-79` labels it simply Dismiss. `docs/downloads/ARCHITECTURE.md` explicitly documents this lifetime.
- **Confidence:** confirmed by reading.
- **Fix direction (S):** persist dismissal or expose its temporary semantics and a way to restore the choice.

### D36 — Cancelling an automatic episode does not communicate that it will be downloaded again (painful)

- **Steps:** Auto-download an unwatched upcoming episode from a followed series. Cancel its partial torrent from Ongoing, or delete its finished file before watching. Keep auto-download enabled, then wait for the next periodic check.
- **Happens:** The same episode is eligible again, since cancellation deletes the library entry entirely and adds no dismissal. This can repeatedly consume data and disk despite an explicit cancellation. The ordinary action's confirmation does not mention it.
- **Expected:** Respect a per-episode cancellation or explain the automatic redownload and offer an explicit skip for this episode.
- **Cause:** `lib/ui/shared/download_actions.dart:250-261,276-292` removes the library entry; `lib/following/auto_downloads.dart:149,159-167,201-209` (`_run`, `_kept`) treats absent entries as eligible, with suppression only via `reviews.skipped`. `lib/following/due_episodes.dart:38-49` includes every otherwise due episode. `lib/following/auto_download_retries.dart:26-31` intentionally does not retry a cancelled *record*, but the UI removes the record entirely. Periodic checks are documented in `docs/downloads/ARCHITECTURE.md`.
- **Confidence:** confirmed by reading.
- **Fix direction (M):** record explicit per-episode skip intent for automatic downloads independently of library cleanup.

### D37 — Automatic copies ignore playback and mobile-data holds after starting (painful)

- **Steps:** With automatic downloading off on mobile data, start an automatic peer copy on Wi-Fi. Begin playback or switch to a mobile connection while the peer remains reachable. Observe copies waiting in the copy queue as well.
- **Happens:** Automatic torrent jobs obey background holds, but already queued or running peer copies proceed without consulting them. Starting a streamed-cache copy can cause the peer to fetch missing torrent pieces as well. A queued copy may start despite subsequent playback or disabled automatic-download intent.
- **Expected:** Apply the same automatic-download policy to copies and give a clear hold reason, resuming when allowed. Manual copies can retain their explicit behavior.
- **Cause:** `lib/library/planner.dart:147-153` hands automatic work to `peerCopyProvider`; `lib/app/bootstrap.dart:241` wires it to `copyIfOffered`. `lib/sync/copies.dart:69-120,153-190` (`start`, `_copy`) sets the origin but has no subscription to `backgroundHoldProvider`, no eligibility predicate and no hold checks before transfer. `lib/downloads/background_hold.dart:21-32` and `slots.dart:62-68` apply the policy only to torrent jobs. `lib/ui/shared/copy_prompt.dart:148-150` confirms buffered sources fetch missing pieces on the source. Actual cellular reachability depends on device/network routing.
- **Confidence:** confirmed by reading for policy bypass; needs a run for a reachable peer over metered data.
- **Fix direction (M):** propagate cancellation/hold policy through automatic-copy scheduling and transfer, with a visible held state.

### D38 — Smart downloads can overfill the requested reserve by starting several peer copies (painful)

- **Steps:** Set Smart to a small watch-time target with many eligible movies available on a paired device. Let it refill while the first copy is still underway.
- **Happens:** The controller can schedule multiple copies in one run despite the first already satisfying the target. The summary's pending watch time remains zero until the copies finish, then the reserve can greatly exceed the configured target. Copies consume their full download budget during that time.
- **Expected:** Include in-flight automatic copies in planned reserve duration and stop making new picks when the target is committed.
- **Cause:** `lib/smart_downloads/providers.dart:11-18` (`smartReserveProvider`) derives reserve from `libraryProvider` and torrent queue only. `lib/sync/copies.dart:107-120,210-224` creates a copying record immediately but adds library ownership only after completion. `lib/library/planner.dart:147-153` returns immediately when a copy is offered; `lib/smart_downloads/controller.dart:225-257,273-283` continues picking until reserve.planned reaches target or six attempts. `lib/library/budget.dart:272-280` already counts live copies, demonstrating the relevant available state. Applies to smart and series automatic copy commitments.
- **Confidence:** confirmed by reading.
- **Fix direction (S):** include automatic copy records in reserve with deduplication against library IDs; treat them as pending until published.

## Paired devices, Android and long sessions

### D28 — Failed and interrupted peer copies disappear, leaving partial files with no row to resume or remove (painful)

- **Steps:** Copy a large film, disconnect the sending device mid-transfer or quit the receiver. Reopen Downloads before the peer comes online, or decide to discard the partial data.
- **Happens:** On failure an error is shown, but the row disappears; on restart the in-memory copy queue is gone. The `.part` file remains so an eventual new offer may resume it. While the peer is offline there is no visible pending/failed copy or way to delete its accumulated bytes through Downloads. The budget also stops counting the partial as soon as the copy row disappears.
- **Expected:** Retain a failed/interrupted copy record with its source, received bytes, retry and discard actions across restart.
- **Cause:** `lib/sync/copies.dart:36-45,227-243` (`_copy`) uses in-memory attempts and retains partial on failure, then removes `copyingProvider` state. `lib/library/notifier.dart:193-198` initializes copying state empty. `lib/sync/elsewhere.dart:74-90` only lists online peers; `lib/library/budget.dart:268-280` includes only live copies, library and holds. `docs/downloads/integrity.md` documents retaining partial data for retries; this finding is the invisible retained data and missing restart path.
- **Confidence:** confirmed by reading.
- **Fix direction (L):** persist resumable copy records (including source/version and actual partial size) and reconcile them with peer reachability and budget after launch.

### D29 — Android reports no background-service failure to the download viewer (painful)

> **Correction on review:** lowered from broken. The missing feedback is confirmed, but whether downloads actually stop needs a device run.

- **Steps:** Start a long download on Android in a situation where the foreground-service start is refused, or Android stops the service after its data-sync allowance. Background or dismiss the app and return later.
- **Happens:** The page still shows ordinary download state and claims downloads continue while Sentorr is open. The service refuses/stops, logs the reason, and waits for app resume to retry; the user has no indication that background protection has failed. Whether the OS then kills the unprotected process depends on the device.
- **Expected:** Display that background downloading is unavailable or interrupted, and show what will resume on reopening.
- **Cause:** `lib/downloads/android/service.dart:232-239,269-273` (`_show`, `_onTaskData`) sets `_blocked` and logs without publishing status. Lines 101-106 retry on resume. `lib/downloads/android/task.dart:24-25` relays timeout. `lib/ui/pages/downloads/ongoing_tab.dart:61-69` provides one generic message. Architecture explicitly requires device checks for OS background limits (`docs/downloads/README.md`).
- **Confidence:** confirmed by reading for absent feedback; needs a run to establish process survival and OS-specific service behavior.
- **Fix direction (M):** publish foreground protection status to the page and show an actionable warning when service start/continuation fails.

### D30 — On a narrow phone, finished-row actions and artwork squeeze the actual title and status (polish)

- **Steps:** In portrait, open Complete at 320–360 logical pixels or with large accessibility text. Inspect a long series/episode name. Try finding Verify or Delete without long-pressing or hovering on the icons. Repeat on a short TV viewport with remote focus.
- **Happens:** Each completed row reserves 96 pixels for artwork, 16 + 8 spacing and three icon controls in a single horizontal Row, before padding and gutters. Only the remaining width can show the name and status, each with ellipsis. Compact mode moves transfer facts underneath but leaves all actions beside the name. The row also has a separate play action and two title links for episodes.
- **Expected:** Keep the title, status and action meanings discoverable at supported widths, with accessible menu or wrapped controls and stable TV focus.
- **Cause:** `lib/ui/pages/downloads/row_frame.dart:70-117,146-194` (`DownloadRowFrame.build`, `_Details.build`) fixes artwork and trailing actions in one row. `download_row.dart:100-115` supplies three icon buttons. `lib/ui/components/buttons.dart:195-246` supplies tooltip/semantic labels, which is good for assistive technologies but requires runtime checking of visual discoverability. `test/ui/downloads_test.dart:564` checks width fit, which does not establish that names or controls are readily usable.
- **Confidence:** needs a run in the app — measure title/status truncation and focus/touch hit targets with long episode and device names, 320/360 px, large text and remote mode. The fixed horizontal allocation is confirmed by reading.
- **Fix direction (S):** use a compact action menu or move actions below the title at tighter widths, with explicit accessible names retained.

## Needs checking in the running app

- D17 — Focus and activation identity during reordering, completion and insertion. Try a long season with the remote on Pause/Cancel, keyboard Tab/Enter and a mouse held over a moving button. Run after collection/group changes settle.
- D30 — Portrait 320/360/390 px, large text, landscape short window, TV navigation and screen-reader labels. Also check segmented-tab width with large counts and Smart enabled; source uses an unwrapped Row with tabs and Open folder.
- D9 — Start navigating before and during the exact-match countdown; test keys consumed by child controls, mouse hover, wheel, touch drag and TV directional focus. Also check closing a review with Escape or tapping outside just as the countdown settles.
- D14 — Force a real engine pause/release failure, a read-only destination and a rejected delete. Verify whether global error handling surfaces any failure. Observe double presses, cancellation during verification and pending copy cancellation.
- D18/D19/D21 — Physically full/removable target volume, stale paths, actual available space vs reserved size, native error strings, partial preservation and same-torrent storage destination when a root changes.
- D22 — Unplug a volume while Complete is idle, then tap the affected row. Check whether any playback screen explicitly announces a fallback before network traffic and whether row refresh waits on unrelated provider activity.
- D37 — Exercise automatic transfers from a still-reachable peer when changing to mobile data, to verify the practical policy bypass.
- D29 — Android phone and TV: denied notification permission, OS foreground start restrictions, Android data-sync service timeout, swipe from recents during preparation/copy/verification, force kill then reopen, notification Pause/Resume, and automatic mobile-data holds. `progress_summary.dart:29-36` and `android/service.dart:149,170-182` exclude peer copies and pre-queue work from foreground protection; verify whether an actual dismissed receiver loses these transfers. Seeding alone deliberately does not keep service running.
- Large library performance: `PageScaffold` uses a `SingleChildScrollView`/`Column` and `DownloadRows` eagerly builds every row. Measure navigation/scroll/focus responsiveness at 500+ entries while concurrent progress ticks rebuild the page. The code alone does not establish perceptible jank.
- Multiple overlapping global sheets: `ReviewDialog._close` and `BudgetPrompt` pop only if their own route is current (`review_dialog.dart:107-110`, `budget_prompt.dart:70-75`). Reproduce by leaving a review countdown underneath a budget or copy prompt, let its underlying record disappear, then close the top sheet and check for an empty blocking route. No claim about actual modal ordering without running it.

## Checked and fine

These are code-path checks and existing test coverage, not new test results.

- Normal manual movie/episode reviews select a candidate and enqueue a single selected file; season review lists all pages of aired episodes in `airedEpisodes` (`season_download.dart:163-179`). Existing `test/library/download_review_test.dart` covers pack reuse, no-review exact choice, a miss blocking confirmation, changing choices and cancellation.
- The current review and copy prompts honor the separate countdown setting (`review_dialog.dart:52`, `copy_prompt.dart:45`); `test/ui/downloads_test.dart:459` and `test/ui/copy_prompt_test.dart` include explicit countdown-off cases. Closing a normal review cancels the lookup/search and clears planning markers. A repeated single-item Download lookup is guarded by the finder (`media/finder.dart:103-117`), and the planner reserves work before awaiting metadata (`planner.dart:125-139`).
- Cancelling an active download and deleting a finished download normally asks for confirmation; queue cancel waits for native owner release before deleting payload, and cleanup retains a record on failure. Existing `test/library/removal_test.dart` checks checks-in-flight, failed release, active stream and startup orphan cleanup.
- Existing completion-command tests exercise pause/cancel and unrelated queue commands during verification. Byte counts at 100% do not alone promote an active transfer to finished; verification precedes completion.
- Resume of an ordinary paused item retains queue position and partial pieces. Saved queue restores unfinished jobs and keeps paused jobs paused. Tests in `test/downloads/queue_test.dart`, `release_and_restore_test.dart` and `background_queue_test.dart` cover the queue and restore policy.
- Stream-then-save offers playing/cached data first, retains the same torrent owner and reuses the verified selection when available (`stream_download.dart:40-104`, `planner_enqueue.dart:40-55,143-168`). If the cache offer expires, `DownloadActions.download` reports the failure and offers a clear retry direction. No new native handoff run was performed.
- Finished-file playback uses the local file when available; offline episode queue fallback reads local library entries. Verification uses saved torrent metadata first, preserves valid pieces for recovery and distinguishes damage from boundary uncertainty (`docs/downloads/integrity.md`, `test/library/integrity_offline_test.dart`, `integrity_result_test.dart`).
- Copy transfer pins the peer version, checks pairing while copying and verifies received payload where metadata is present. Explicit cancel has serialized cleanup preventing deletion of a newer replacement copy. Existing `test/sync/copy_robustness_test.dart`, `copy_replacement_test.dart`, `copy_test.dart` cover these mechanics.
- Smart reserve intentionally includes ordinary series automatic downloads, so its ready duration may be greater than the visible Smart rows (`smart_downloads/reserve.dart:46-76`). It correctly excludes known failed and watched entries. Gating new smart picks on playback/offline/mobile and foreground downloads is implemented.
- Per-device remote rows include explicit copy/download-here actions; direct remote playback pins the chosen device's media. Remote entries are only shown while reachable. The manual vs paired source selection follows the documented sync continuity design.
- Shared controls expose labels and keyboard activation for Enter, Space, Select and gamepad A. Remote focus calls `Scrollable.ensureVisible` (`interactive.dart:94-119`); row container retains child semantics (`row_frame.dart:50-54`). Actual traversal and dynamic focus stability remain D17/D30.

## Deliberate behaviour worth reconsidering

- D5/D6 — Alternate-source fallback is documented and helps failed metadata and incomplete season packs. A user-confirmed release and the data already stored deserve visible treatment when fallback changes them.
- D11 — Strict queue order matches the documented queue policy, but a metadata-resolved dead torrent can occupy a slot forever.
- D16 — The tab intentionally follows live activity until explicitly picked, and resets upon reentry. The mid-session switch is the friction.
- D18 — The architecture uses a logical budget rather than physical disk availability. Both limits matter when a target disk is nearly full.
- D21 — A shared torrent requires a single save folder. Retaining its old destination protects the pack, but a new download after a directory change needs disclosure.
- D27 — Auto-download dismissals intentionally live until restart. The label does not communicate this.
- D35 — Sharing has deliberately global ratio/time policy and independent completion and seeding lifetimes. A user wanting to stop one share should be able to retain their file. See also D26 for ready notifications.
- Pausing a download while its torrent is being watched deliberately leaves the stream active, and both may share received pieces (`docs/downloads/README.md`, `ARCHITECTURE.md`). A paused row can still gain progress from the active stream. Clarifying that the download's hold is paused while playback continues would prevent confusion.
- Automatic storage eviction deliberately protects manual entries and makes room by discarding watched automatic files, then unwatched smart picks. D24 highlights the missing user-facing way to protect a regular automatic entry. Turning off Smart retains finished picks but drops unfinished ones (`smart_downloads/upkeep.dart:42-55`), another policy that needs clear confirmation in settings rather than surprise in Downloads.
