# Lists usability audit

## Summary

24 findings: **2 broken, 6 painful, 15 annoying, 1 polish**. Source audit only. Existing tests were inspected, not executed. Collection grouping and its related work are excluded. The five most worth fixing are:

- **L1** A manually followed series cannot register normal viewing progress before its follow baseline.
- **L2** Sync can turn genuinely watched episodes back into an unwatched manual follow.
- **L3** Removing a series from Continue watching leaves its episode progress and can immediately suggest it again.
- **L7** The New episodes count has no corresponding list of available episodes.
- **L8** Missing two releases can make both disappear from the update count and alerts.

## Starting, moving and finishing titles

### L1 — Adding a series to Watching before starting it prevents early episodes from counting (broken)

- **Steps:** Add a show with two aired seasons to Watching, then play its first episode and finish it. Return to Lists.
- **Happens:** The series stays a manual follow, with a baseline at the latest aired episode. The poster continues to show ordinary title facts instead of standing, New episodes says Added, and earlier episodes never count as watched in the series record. A finished history entry does not provide a next episode because manual follows do not resolve continuation. Playing again can start the show from the beginning. Marking a season watched by hand can repair the baseline, at the cost of marking the whole season.
- **Expected:** Subscribe to new releases without treating the subscription baseline as the viewer's playback position. The first real viewing should establish progress.
- **Cause:** `lib/following/notifier.dart:115–145` `follow` stores latest aired as `reached`, progress 1, manual true. `record:71–84` returns early for any earlier episode (the manual exception only applies to equal episode progress). `lib/following/models.dart:112–119` `watched` also returns the old record for earlier episodes. `lib/lists/series_standing.dart:53` `standingOf` returns null for manual; `lib/titles/pick_up.dart:134–136` `localPickUp` treats manual as never started once the history item finishes. `test/following/follow_test.dart` verifies the intentional notification baseline, but does not exercise watching an older episode afterward.
- **Confidence:** confirmed by reading.
- **Fix direction:** Track notification baseline independently from actual viewing position, or explicitly replace manual progress on the first recorded viewing while retaining notification information. M.

### L4 — A movie can be Completed and still appear in Continue watching (annoying)

> **Correction on review:** lowered from painful. It only affects movies stopped between 90% and 93%.

- **Steps:** Watch a movie to 91% of its runtime and stop. Open Lists, then Completed, then Watching.
- **Happens:** Completed contains the movie while Watching's Continue watching shelf still offers to resume it. Finishing the remaining minutes is a workaround, but the two surfaces disagree about whether the movie is done.
- **Expected:** Completion, rewatch and resume use one completion boundary or explain a deliberate distinction.
- **Cause:** `lib/lists/notifier.dart:155–166` `record` uses `FollowedSeries.caughtUpFraction` (.9, `lib/following/models.dart:38`) for movies as well as episodes. `lib/watching/models.dart:42,67` `finishedFraction` is .93; `lib/watching/notifier.dart:191–196` `inProgressEntries` applies .9 only to episodes. `lib/home/watch_activity.dart:13–21,51–54` `continueHiddenProvider` does not exclude Completed.
- **Confidence:** confirmed by reading.
- **Fix direction:** Align the movie completion and resume thresholds and define the corresponding rewatch transition. S.

### L5 — An earlier manual list change can be overwritten by the first progress save (annoying)

- **Steps:** Start a planned title, then move it to Paused or remove it before it reaches 30 seconds, while playback remains open in the mini player or on a paired device that has synced the change. Let playback pass 30 seconds.
- **Happens:** It returns to Watching according to the status captured when playback opened, even though the viewer has since explicitly changed it. This is distinct from automatic completion racing a slow metadata lookup (T25).
- **Expected:** An explicit change after playback opened wins over that opening's automatic transition.
- **Cause:** `lib/player/engine_provider.dart:35–38` calls `started`; `lib/lists/notifier.dart:114–129` `_opened` caches the choice, and `record:150–153` applies it without comparing intervening `set` or `merge` changes. Minimum position is 30 seconds in `lib/watching/notifier.dart:35`.
- **Confidence:** confirmed by reading; reproduce with playback continuing while the Lists change is made.
- **Fix direction:** Record the list revision/intent at opening and discard the pending automatic change when a newer explicit change arrives. S.

### L6 — An ended show can remain Watching after its finale has been watched (annoying)

> **Correction on review:** lowered from painful. It needs the finale to be watched offline or before IMDb marks the series ended, and Completed can be set by hand.

- **Steps:** Watch the final episode of an ended series from a downloaded copy while offline and with uncached metadata, or finish a currently airing series before IMDb marks it ended. Later reconnect or return after its catalogue is updated.
- **Happens:** It remains Watching even if the poster eventually says All watched. Automatic completion is evaluated during progress recording only; a failed lookup is logged, and the standing lookup does not reconcile the list. Completion is also cached per episode inside the notifier, including a false result when the series was still airing. Manual completion is available.
- **Expected:** When reliable metadata establishes that every episode of an ended series has been seen, reconcile automatic membership or offer a clear completion action.
- **Cause:** `lib/lists/notifier.dart:157–201` `record`, `_finishes` and `_checked`; `lib/lists/series_standing.dart:65–76,97–120` calculates classification independently. `lib/player/engine_tracking.dart:97–111` invokes the list evaluation as part of playback persistence.
- **Confidence:** confirmed by reading.
- **Fix direction:** Reconcile finished-series standing after successful metadata refresh, respecting explicitly chosen statuses and avoiding permanent negative completion caching. M.

## Continue watching, removing and resetting

### L3 — Removing a series from Continue watching can leave it on the same shelf (broken)

> **Correction on review:** raised from painful. For a series this fails every time there is an aired episode to offer: `history.remove` leaves the follow record, and `pickUpFor` offers the same unfinished episode again. Pausing or dropping the series does hide it.

- **Steps:** Stop partway through an episode of a series. In Lists > Watching, remove its Continue watching card and accept the message saying its progress is forgotten.
- **Happens:** Only watch history and cached next episodes are removed. The followed series still records the furthest episode and its progress. The shelf resolves that episode again from metadata and offers it from the beginning, or offers a later episode if caught up. Its poster still shows standing and earlier episodes remain watched. The user cannot remove the suggestion using the same control because synthetic next entries have position zero.
- **Expected:** Explain whether the action hides the suggestion or resets viewing progress, and make the chosen action actually take effect.
- **Cause:** `lib/ui/pages/home/continue_shelf.dart:137–149` `onRemove` calls `history.remove`; `lib/watching/notifier.dart:100–106` deletes history only. `lib/home/continue_rows.dart:43–69` recreates rows from follow records; `lib/titles/pick_up.dart:63–71` resolves the reached episode or next one. The remove control requires position > zero.
- **Confidence:** confirmed by reading.
- **Fix direction:** Offer hide/remove from Continue watching separately from forgetting episode progress, with a durable suppression state or a coordinated reset. M.

### L9 — Clear all promises a fresh start but leaves series standing intact (painful)

- **Steps:** Have several partially watched movies and series, plus series with only next-episode suggestions. Use Clear all in Lists > Watching and accept “Everything you started plays from the start next time.”
- **Happens:** All per-item resume records, even those for titles on Paused or Dropped, are erased. Series' reached episodes, watched marks and status survive, and Continue watching can repopulate from them. A series resumes its reached episode or next episode from the beginning rather than starting at its first episode. The action has no undo. Clear all is enabled by any global in-progress record, even one hidden from this shelf; it can be absent when the visible items are all next-episode suggestions.
- **Expected:** Scope the destructive operation to what its label describes and explain the distinction between resume timestamps, series progress and list membership.
- **Cause:** `lib/ui/pages/home/continue_shelf.dart:76–78,181–198` `_ClearProgress`; `lib/watching/notifier.dart:135–145` `clear` deletes the entire history and cache. `lib/home/continue_rows.dart:43–69` and `lib/titles/pick_up.dart:65–71` reconstruct series continuation from following.
- **Confidence:** confirmed by reading.
- **Fix direction:** Make clearing visible resume suggestions and resetting all viewing history distinct actions, with accurate confirmation and coordinated state changes. M.

### L10 — Removing a show promises its downloads stop, but queued transfers continue (annoying)

- **Steps:** Turn on series downloads, wait until an automatic episode is downloading, then remove the series from New episodes using the confirmation.
- **Happens:** Future automatic planning is stopped, but already queued downloads are still owned by the library and may finish. The ready notification can still be delivered after removal. The confirmation does not distinguish existing files/transfers from future scheduling, or mention that watch history is retained. This is a misleading promise about the removal action, independent of Downloads' cancellation controls.
- **Expected:** State what will happen to existing transfers, files, notifications and viewing progress, with a choice when appropriate.
- **Cause:** `lib/ui/components/list_button.dart:102–114` `removeFromLists` says “Any new-episode notifications and downloads set for it stop too” and calls only `lists.set(title,null)`. `lib/lists/notifier.dart:87–108` changes membership only. `lib/following/auto_downloads.dart:125–155,220–222` cancels future planning, but `_ready:256–272` tests origin and global ready-notification preference without checking tracking.
- **Confidence:** confirmed by reading.
- **Fix direction:** Clarify retained history/files and existing transfers in the confirmation; suppress or explicitly explain ready notifications after removal. S.

## New episodes and following

### L7 — The New episodes count has no corresponding list of available episodes (painful)

- **Steps:** Follow several series, catch up with one and wait until a new episode airs. Observe New episodes 1 and select it. Repeat with no new episodes, a movie-only Watching list or a new season released in one drop.
- **Happens:** The count measures recent immediately-next releases, while the panel lists every tracked series in follow order and provides switches. There is no marker identifying the counted release, episode title, air date, or route from the badge to the available episodes. A returning season counted on Home through the separate new-seasons provider may have no count here. Zero is omitted and the section still contains many series. The settings surface is deliberate, as the rail comment explains, but the navigation label and badge promise an inbox.
- **Expected:** A count reflecting the destination, with a way to identify and act on each represented release.
- **Cause:** `lib/ui/pages/lists/list_sections.dart:47–56` `sectionCountsProvider` uses `newEpisodesProvider.value?.length`; `lib/ui/pages/lists/new_episodes_panel.dart:40–92` renders `trackedSeriesProvider` only. `lib/home/series_updates.dart:53–85,88–101` defines separate next-episode and season-return results. `lib/ui/pages/lists/list_rail.dart:10–12` documents configuration intent.
- **Confidence:** confirmed by reading.
- **Fix direction:** Present actionable release rows corresponding to the badge, and retain the separate subscription settings below or under a clearly named section. M.

### L8 — Missing two weekly episodes makes both disappear from new-release alerts (painful)

- **Steps:** Catch up through S2 E3, leave Sentorr closed for two weekly releases, then open it while E5 is the latest episode. Alternatively leave it running offline through both releases.
- **Happens:** The check examines only E5 and requires E4 to have been seen. Neither E4 nor E5 contributes to New episodes or triggers the usual new-episode alert. Catching up through E4 can make E5 appear again. Whole-season drops have special handling, and automatic downloads separately look for all due episodes, so the missed weekly-release case persists even if downloads work.
- **Expected:** A viewer who was caught up should still discover missed releases when returning, with a count or notification for the backlog and the earliest next episode.
- **Cause:** `lib/following/latest_episode.dart:74–99` `latestEpisode` returns only the newest episode. `lib/following/releases.dart:6–11,33–40` `isNextFor`, `shouldNotify` require its predecessor; `lib/home/series_updates.dart:53–64` applies that predicate to the count; `lib/following/release_alerts.dart:73–76,106–119` uses the same newest-only check. `lib/following/due_episodes.dart:9–57` already finds older due episodes for download. Tests in `test/following/releases_test.dart` and `test/home/series_updates_test.dart` affirm the current immediate-next rule.
- **Confidence:** confirmed by reading.
- **Fix direction:** Derive updates from the earliest unseen aired episode and aggregate later releases, with sensible notification deduplication. M.

### L11 — A failed New episodes check is displayed as an ordinary zero count (annoying)

> **Correction on review:** lowered from painful. It is a missing status on a badge and clears at the next successful check.

- **Steps:** Open Lists with a large set of tracked shows, then do so offline or while one of the metadata requests fails.
- **Happens:** The badge is omitted during the initial load and when all checks fail, exactly as when there are zero releases. Partial failures are skipped and the count looks authoritative. The settings rows may show individual standing failures, but these are different lookups and manual follows normally have no standing lookup at all. There is no indication of last successful availability check or that the badge is incomplete.
- **Expected:** Distinguish checking, unavailable, partial and confirmed zero counts.
- **Cause:** `lib/home/series_updates.dart:27–46` `seriesUpdatesProvider` catches individual exceptions, drops failed results and throws only when none were found; `lib/ui/pages/lists/list_sections.dart:54–56,75` collapses missing value to zero; `lib/ui/pages/lists/list_rail.dart:121–129` omits zero. The panel `new_episodes_panel.dart:40–92` does not observe this async state.
- **Confidence:** confirmed by reading. The all-failed exception is held by a FutureProvider, so this is an absent status display rather than an uncaught callback error.
- **Fix direction:** Keep check status and per-series failures with the release count and present stale/partial data as such. M.

### L12 — A manual follow can miss the first episode of a series (annoying)

- **Steps:** Place an announced series with no aired episodes on Watching. Its first episode airs on its own, then the second releases.
- **Happens:** The first episode can generate an alert via the season-drop predicate, yet the New episodes badge never counts it because there is no predecessor. After a second weekly episode airs, the manual baseline is still S1 E0 and it cannot qualify as immediately next. The viewer may receive the premiere notification but see no update count.
- **Expected:** A followed upcoming premiere should be counted consistently with its alert and stay discoverable until the viewer begins or dismisses it.
- **Cause:** `lib/following/notifier.dart:134–142` `follow` saves S1 E0 where nothing has aired. `lib/following/releases.dart:6–11` `isNextFor` rejects null predecessor; `isSeasonDropFor:16–24` explicitly allows season one without a finale. `lib/home/series_updates.dart:60–62,77–83` the episode count excludes premiere, and the returning-season list requires season > 1. `test/following/releases_test.dart:134` confirms that a premiere notification is intended.
- **Confidence:** confirmed by reading.
- **Fix direction:** Define premiere eligibility once and use it for release count, notification and visible release entry. S.

### L13 — A show marked Completed does not return when a new season is announced (painful)

- **Steps:** Mark a running show Completed after catching up, or finish a show IMDb once described as ended. Leave it on that list until a new season airs.
- **Happens:** No New episodes row, count, alert or series automatic download is produced for the show. Its poster may acquire a different standing when metadata is loaded, but membership stays Completed until the viewer plays an episode later than their previous progress or manually moves it. The code deliberately limits tracking to active lists; the viewer has no explanation that Completed is an unsubscribe decision.
- **Expected:** Make the consequence clear, especially for a running show, and surface a new season of a previously completed title if the viewer opted to follow it.
- **Cause:** `lib/following/tracked.dart:10–27` requires Watching or Rewatching; `lib/lists/notifier.dart:62–90,120–137` manual completion and new-episode playback transition; `lib/following/release_alerts.dart:59–63` only checks tracked records. `lib/lists/series_standing.dart:65–76` only calculates standing.
- **Confidence:** confirmed by reading.
- **Fix direction:** Explain Completed's effect on tracking and offer a way to stay subscribed after catching up or a clear return-to-Watching action when new episodes are discovered. M.

### L14 — Up next can name an unavailable episode (annoying)

- **Steps:** Finish all aired episodes of a series and then unmark a season or reach an episode beyond one with a missing number/date. Compare the poster standing with its available next episode. For the simple gap case, use a catalogue with S1 E1 and E3 aired, E2 absent or undated, then finish E1.
- **Happens:** The standalone standing label invents the next episode number by adding one, without resolving that episode or its air date. The reset branch does the same up to its computed season length. The badge may indicate a gap episode while actual pickup resolves another aired item, or no item. Undated automatic pickup itself is covered by T5 and is excluded here.
- **Expected:** The Lists standing should name a known, aired next episode or say its availability is unknown.
- **Cause:** `lib/lists/series_standing.dart:55–62,70–76` `standingOf` constructs `UpNext` from numeric increments. `lib/titles/pick_up.dart:54–71` resolves with `dueEpisodes`, which filters by actual dates and episode numbers (`lib/following/due_episodes.dart:38–49`).
- **Confidence:** confirmed by reading for a number gap; check reset cases against actual catalogue data.
- **Fix direction:** Share the resolved next aired item and explicit unknown state between pickup and standing. M.

### L15 — New episodes dates can make recent rewatches look like old activity (annoying)

- **Steps:** Watch a later episode, return weeks later and rewatch an earlier season. Open Lists > New episodes.
- **Happens:** The row still reflects the furthest episode and date from the old viewing. The date looks like recent viewing activity but earlier playback is ignored. Rewatching can be listed as a separate membership yet the panel heading only says “Series you are watching”. The row's data is specifically furthest progress, deliberately monotonic, so this is misleading activity information rather than lost completion history.
- **Expected:** Distinguish furthest reached from last watched and label rewatching where applicable.
- **Cause:** `lib/following/notifier.dart:71–84` `record` ignores earlier progress, `lib/following/models.dart:48–49,112–119` `watchedAt` belongs to the furthest episode, `lib/ui/pages/lists/new_episodes_panel.dart:23–32,47–56` `_reachedLine` combines standing and relative date; `lib/following/tracked.dart:16–18` includes Rewatching.
- **Confidence:** confirmed by reading.
- **Fix direction:** Present last activity from history or label the existing date explicitly as the date furthest progress was recorded. S.

## Finding titles and reaching controls

### L16 — Finding a particular saved title requires scanning the entire section (painful)

- **Steps:** Build a planned or completed list of hundreds of titles, then find a movie added months ago or all series that are caught up.
- **Happens:** The section offers only its insertion/change order. There is no local text search, alphabetical sort or filter for movies/series, standing or progress. The catalog search is a workaround when the exact title is known, but cannot narrow the saved list. On New episodes the switches have the same issue because every tracked series is rendered in one settings group.
- **Expected:** Search and basic sorting/filtering of the viewer's own library, without leaving the section.
- **Cause:** `lib/ui/pages/lists/lists_page.dart:117–139` `_SectionBody` only filters status; `lib/lists/notifier.dart:29,101–108` list order comes from changes; `lib/ui/pages/lists/new_episodes_panel.dart:41–92` builds every tracked series; `lib/ui/pages/lists/list_sections.dart:65–79` has only status tabs.
- **Confidence:** confirmed by reading.
- **Fix direction:** Add local title search and simple sort/type filters, preserving the viewer's current section. M.

### L17 — Large sections mount all posters and request standing for offscreen series (annoying)

- **Steps:** Open Watching or Completed with hundreds of series, then switch sections and back on a phone or slow connection.
- **Happens:** The entire grid lays out inside the outer vertical scroll view. Even offscreen posters subscribe to their standing provider, which can fetch episode and title metadata. New episodes similarly mounts every settings row. Switching sections disposes/recreates the body and repeats work, although repository caches may help. The eager work is confirmed, but frame stalls, bandwidth and memory cost have not been measured.
- **Expected:** Build and resolve the visible rows plus a modest lookahead so a large library stays usable.
- **Cause:** `lib/ui/pages/lists/lists_page.dart:33–46,69–73,93–105` scrolling parent and fresh body; `lib/ui/pages/lists/list_grid.dart:53–69` shrink-wrapped non-scrollable grid; installed Flutter `packages/flutter/lib/src/rendering/viewport.dart:2150–2170` `RenderShrinkWrappingViewport._attemptLayout` explicitly builds everything for infinite main-axis extent. `lib/ui/pages/lists/list_poster.dart:23–27` watches standing per series, `lib/lists/series_standing.dart:97–120` auto-disposes it. `new_episodes_panel.dart:52–56,140–144` eagerly builds subscriptions in a Column.
- **Confidence:** confirmed by reading for eager mounting and requests; needs a run for actual latency and memory.
- **Fix direction:** Use one sliver-based scrollable per section with lazy poster and settings rows, and cache standing appropriately. L.

### L18 — Phone sections become inaccessible without scrolling back through the whole list (annoying)

> **Correction on review:** lowered from painful. The tabs are still there after scrolling up.

- **Steps:** On a phone, scroll near the bottom of a long Completed or Planned list and want to switch to Watching. On desktop instead, select another populated section while deep in the grid.
- **Happens:** Compact tabs live at the top of the same vertical scroller, so changing sections requires going back to that top. Wide mode keeps the rail, but every section shares the right-hand scroll view's offset with no per-section restoration or explicit reset; switching to a similarly long section can start partway down it. Switching to a short one clamps the shared offset and sacrifices the prior place. This concerns switching sections while still in Lists. Ordinary Back navigation now keeps the page mounted (see Checked and fine).
- **Expected:** Keep section navigation reachable and each section's browsing position predictable.
- **Cause:** `lib/ui/pages/lists/lists_page.dart:32–46,66–74` `ListsPage` shares one scroll view per layout; `_Section:92–105` changes only its child. No section-specific controller/key is supplied. Installed Flutter `packages/flutter/lib/src/widgets/single_child_scroll_view.dart:497–515` `_RenderSingleChildViewport.performLayout` corrects offset when it exceeds the new content extent.
- **Confidence:** confirmed by reading for compact navigation; needs a run for exact desktop offset through the AnimatedSwitcher transition.
- **Fix direction:** Keep section navigation pinned or otherwise reachable while scrolling and retain/reset scroll positions intentionally when the selected section changes. M.

### L19 — The fixed rail cannot fit all sections in short wide windows (annoying)

- **Steps:** Use a landscape phone or a short wide desktop content area below 325 logical pixels high after shell navigation and padding. Try to select New episodes or the last lists with remote, keyboard or touch.
- **Happens:** The rail needs 325 logical pixels (seven 40-high items, seven 4-pixel gaps, 17-pixel divider) before page padding. Its parent Row has a finite height, and it is a non-scrolling Column. The last controls can overflow the available area and there is no rail scroll mechanism. A 480-high desktop window may still fit depending on shell/docked player height; landscape is the more likely case.
- **Expected:** All section controls remain reachable on short windows.
- **Cause:** `lib/ui/pages/lists/list_rail.dart:19–29,41–73` `ListRail`; `lib/ui/pages/lists/lists_page.dart:32,53–74` chooses by width only. `lib/ui/shared/layout/layout_size.dart:52–55` exposes short/landscape but is unused here.
- **Confidence:** needs a run in the app. Check width >=600 and constrained page heights around 280–345, with the shell and docked player; look for RenderFlex overflow and whether the final focus target can be reached.
- **Fix direction:** Make the rail scrollable or use compact tabs in short layouts. S.

### L20 — Long title and progress labels are cut to a single line (polish)

- **Steps:** On a narrow phone or with large accessibility text, open a list containing similarly named series or a rewatched series with standing and rewatch count.
- **Happens:** Posters reserve one title line and one fact line. Long names are ellipsized and later facts such as rewatch count can vanish behind standing. New episodes row names wrap, but their subtitle also uses one ellipsized line. The full name is available by opening the title and to the poster's semantic label, so alternative access exists.
- **Expected:** Enough room to identify saved titles and significant progress, or a straightforward way to reveal the full label.
- **Cause:** `lib/ui/components/cards/card_parts.dart:76–102,116–124` `MetaLine`, `CardTitle`; `lib/ui/pages/lists/list_grid.dart:61` reserves `PosterCard.textHeight`; `lib/ui/pages/lists/list_poster.dart:30–50` orders standing before rewatches; `lib/ui/pages/lists/new_episodes_panel.dart:145–151` `_StandingSubtitle` ellipsizes.
- **Confidence:** confirmed by reading; actual truncation depends on text/width.
- **Fix direction:** Allow an extra line at narrow widths or larger text scales and prioritize viewing progress. S.

## Paired devices and restart

### L2 — A manual subscription baseline can erase real viewing standing during sync (painful)

- **Steps:** With two paired devices temporarily disconnected, use one to add a series with many aired episodes to Watching without playing it. On the other, start S1 E1 and watch it through. Reconnect and view the series on both devices.
- **Happens:** The manual follow has the highest episode number, even though it represents a subscription baseline, not something watched. The merge chooses that record's reached/progress/manual. The viewing device's genuine episode completion is lost from followed standing on both, despite history still recording playback. A later merge of the retained original contributions can preserve that mistaken result. The user has to re-mark viewing or play at/beyond the baseline.
- **Expected:** Actual episode progress wins over a synthetic follow baseline without losing subscription information.
- **Cause:** `lib/following/notifier.dart:134–142` creates manual progress at latest; `lib/following/snapshot.dart:158–166,197–208` `_mergeFields` chooses highest number/progress before considering manual; `lib/sync/user_state.dart:41–43` merges following independently from lists; `lib/lists/series_standing.dart:53` suppresses standing for manual records. Tests in `test/following/snapshot_test.dart` check furthest progress merging with regular records.
- **Confidence:** confirmed by reading.
- **Fix direction:** Separate actual watched progress from baseline, migrate existing manual records and test both merge orders. M.

### L21 — A deletion can come back after a device has been away for three months (annoying)

- **Steps:** Remove a series from Lists, keep an old paired device or backup that still has it on Watching, let the removal age past 90 days and restart or merge another snapshot before reconnecting/restoring that old state.
- **Happens:** The deletion record expires and old membership can return. Because following and history were intentionally retained on removal, it may also resume notifications and suggestions when restored. This is an explicit retention trade-off, and requires a long absence, hence annoying.
- **Expected:** The viewer should know the limit of deletion retention, and removal of a synchronized library entry should have durable semantics for long-offline devices.
- **Cause:** `lib/lists/snapshot.dart:14–16,28–34,46–50` `removalMemory`, `of`, `fromJson` discard older tombstones. `lib/lists/notifier.dart:208–216` `merge` accepts remaining entries. `docs/sync/ARCHITECTURE.md:34–49` documents the 90-day policy and logical revisions.
- **Confidence:** confirmed by reading; expiry requires pruning before old state wins a later merge.
- **Fix direction:** Retain compact deletion markers until known peers acknowledge them, or make retention and restoring old snapshots explicit. M.

### L22 — Concurrent list edits can silently lose a rewatch count (annoying)

- **Steps:** After syncing the same completed movie, disconnect two devices. Rewatch it fully on both, or finish a rewatch on one while moving it to Paused on the other. Reconnect.
- **Happens:** Both devices converge on a whole record, including its rewatch count. Two independent finishes from a common count of zero can result in a count of one. Concurrent status change may also replace the newly incremented count with the existing count. The deterministic merge is deliberate, but count represents completed viewings and the winning record can discard independent viewing activity.
- **Expected:** Independent completed rewatch events should survive synchronization even if membership must pick a single winner.
- **Cause:** `lib/lists/notifier.dart:101–108,162–166` `_set`, `record` increment the local integer. `lib/lists/snapshot.dart:19–25,55–66` `merge`, `compareListEntries` select an entire entry. `lib/shared/state_clock.dart:49–54` compares logical revisions before timestamps. Existing `test/lists/lists_test.dart:170` checks last-entry merge, not independent increments.
- **Confidence:** confirmed by reading.
- **Fix direction:** Merge completion events or per-device rewatch contributions separately from status, if accurate cross-device counts matter. M.

### L23 — Retrying a failed save by selecting the same list does not save it again (annoying)

- **Steps:** Move a title while local storage is full or temporarily unwritable. Free space, select the same list again, then restart without another membership change or a sync retry.
- **Happens:** The in-memory entry changes immediately, even though the save fails. The generic Unexpected error toast is shown for the rejected action. Selecting the already displayed status returns successfully without attempting to persist it; after restart the older status may return. A different list change or a merge that retries dirty state can repair it.
- **Expected:** Failed persistence should show an accurate status and provide a straightforward retry on the affected entry.
- **Cause:** `lib/lists/notifier.dart:93–108` `_set` exits when the status matches; `_commit:222–232` publishes state before awaiting disk and retains `_dirty` on error. `merge:208–216` has a dirty retry path; ordinary `set` does not. `lib/shared/persistence/json_file_store.dart:83–99` `_drain` propagates write failures. The global error handler is in `lib/shared/errors/error_reports.dart:100`.
- **Confidence:** confirmed by reading; requires local write failure, hence annoying.
- **Fix direction:** Retry the unsaved snapshot on an equivalent set or expose a failed-save state and retry action. S.

### L24 — Saved posters and names can stay stale after catalogue details improve (annoying)

- **Steps:** Save a title with missing artwork or a provisional title, then revisit it once IMDb has corrected the facts or added a poster. Return to Lists without moving it between statuses.
- **Happens:** The list continues to use the saved title metadata, including the missing image or old name, despite obtaining newer information on the title page. Selecting its existing status does not update the snapshot. A status move using the refreshed title object can replace it. This preserves offline display but has no visible mechanism to refresh stored summary facts.
- **Expected:** Retain offline facts and refresh the list's title summary when newer catalogue data is successfully retrieved.
- **Cause:** `lib/ui/pages/lists/list_poster.dart:22–30` `ListPoster` reads `entry.title`; `lib/ui/components/cards/title_poster.dart:39–45` builds the display directly from that object. `lib/lists/notifier.dart:98–108` `_set` skips same-status updates and otherwise takes the provided title. `lib/watching/title_codec.dart:5–19` persists the summary; `lib/ui/components/title_artwork.dart:24–26` uses a placeholder if it has no image.
- **Confidence:** confirmed by reading.
- **Fix direction:** Refresh saved summary fields after successful catalogue lookups without changing membership, its ordering or progress. M.

## Needs checking in the running app

- Open a large library with uncached metadata, measure first meaningful display, memory and request volume on desktop and Android TV. Confirm L17's practical cost.
- Check L18 offset during a switch between similarly long sections, and after resizing from rail to tabs. Verify selected tabs are scrolled into view when selection originated elsewhere (e.g. a Home shelf link). Confirm Back retains scroll and the selected section through the mounted page stack, including when metadata updates while the route is open.
- Check L19 on a short landscape viewport and with a docked player. Exercise D-pad traversal to all seven controls, then into a long poster grid and back. Compare keyboard Tab and arrows with mouse and touch. `Interactive` already registers Enter, Space, Select and gamepad A and calls `Scrollable.ensureVisible` for remote focus (`lib/ui/components/interactive.dart:87–119`), so remote inaccessibility at ordinary heights has not been established.
- Check focus retention when a paired device removes/reorders a focused title or New episodes row. Grid tiles have `ValueKey` through `GridCascade` but no index lookup in the grid builder; settings rows have no per-series key. Actual destination after focus disposal requires validation.
- Try large accessibility text and long similar names at 320–390 logical-pixel widths; verify tabs and rail fixed heights, the standing label and metadata truncation. Confirm the touch route through the title opens the intended selected title.
- Check offline/online restoration on a large library with stale catalogue responses, especially returning shows and manual follows. Measure whether standing refreshes while Lists remains open after background release checks. Standing watches follow progress, not release-check invalidation.

## Checked and fine

- Empty lists have explicit, status-specific guidance. All six membership counts are derived from the same live list entries as the grids, and a removed entry disappears immediately. New episodes has a separate empty explanation. Existing `test/ui/lists_page_test.dart` exercises every section at 390, 800 and 1440 wide (not short heights or large text).
- Previously known Back rebuild and loss of section/scroll have been addressed in code. `lib/ui/components/app_shell.dart:86–106` keeps the destination beneath opened routes; `lib/ui/components/page_stack.dart:18–46,64–81` `FadePageStack` keeps visited pages mounted when switching destinations. `test/ui/page_stack_test.dart:25–57` checks retained state. `lib/ui/pages/lists/list_sections.dart:34–45` also holds selection outside the widget in a non-auto-disposing Notifier. In normal navigation the scroll view remains mounted; verify the specific Lists Back path in a run. A restart still defaults to Watching and re-tapping a tab still only sets selection.
- Ordinary moves are immediate, exclusive and persisted, with no separate per-section copies to become stale. Removing from lists is confirmed and old history follows remain hidden deliberately (`continueHiddenProvider`, `removedListTitlesProvider`). The known destructive Completed action and failed lookup are still present; explicit newer status changes invalidate pending Completed lookups (`test/following/intent_regressions_test.dart:188`).
- Latest episode lookup, Completed lookup and due episode enumeration traverse episode pages; announced seasons with no aired episodes fall back to earlier seasons. `test/following/intent_regressions_test.dart:229`, `test/lists/completed_episodes_test.dart` and `test/home/series_updates_test.dart:51` cover this. The remaining number/date issue in L14 concerns standing labels, not the earlier first-page completion bug.
- A muted series can still appear as an update, which is appropriate because muting alerts does not mean it has been watched. Alert service rereads tracking and notification flags after metadata returns, deduplicates the last notice and retains it for retry if permission is denied (`test/following/release_alerts_test.dart`). New-episode checks run periodically while the app is running, including in the tray.
- No automatic new-episode work for Paused, Dropped or Planned. Both Watching and Rewatching are tracked, and their switches are available in the New episodes panel (the title menu difference is T9). Automatic planning rechecks eligibility on membership and setting changes and cancels pending planning, covered by `test/following/intent_regressions_test.dart`.
- Uncached posters and series progress are separate from saved list membership. Stored title facts let a list render without first fetching title details. Missing artwork uses a movie-icon placeholder (`lib/ui/components/title_artwork.dart:24–26`); metadata lookup errors display Couldn’t check episodes on ordinary non-manual series posters. No evidence that missing artwork removes the title.
- Paired normal edits converge through independent snapshots and a deterministic revision ordering. A fresh tombstone beats an older unchanged entry; `test/lists/lists_test.dart:160–190` and `test/lists/removed_viewing_test.dart` cover removal and sync. Per-series automatic-download preferences are device-local by design, notification choices sync (T29 covers the presentation issue).
- Series names in New episodes remain plain text. Known lack of bulk selection, right-click menus, desktop refresh, notification deep link to episode, early-episode inferred watched behavior, and failed pickup feedback remain as described in the assignment. Preview interactions are covered by previews.md; Home-only removal behavior is outside this report.

## Deliberate behaviour worth reconsidering

- Membership records describe explicit list changes, not last played activity. Playback of a title already on Watching does not reorder it, because `_set` returns when the status matches. Provide sorting by activity when useful (L16).
- Release availability uses an intentionally conservative date cutoff at the end of the named day in US Pacific standard time; undated or partially dated episodes are excluded. This avoids premature announcements. T5 and T11 cover the consequences for title playback and title display. Lists should distinguish unavailable dates from genuine absence of new episodes (L11, L14).
- The 45-day episode and 120-day returning-season windows, plus the next-episode predicate, intentionally prioritize fresh relevant releases. A library viewer returning after a long break needs an accessible backlog as well (L8). The 90-day deletion memory similarly trades retention for storage (L21).
- A manual subscription starts at the latest aired episode for notification purposes. Retain the ability to subscribe without starting the show, but distinguish that baseline from actual watch progress (L1, L2).
- Completed and other inactive lists stop tracking; removing membership retains watched history and downloaded files. Confirmation could communicate both effects clearly (L10, L13).
