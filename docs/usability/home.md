# Home usability audit

## Summary

**1 broken, 3 painful, 16 annoying, 2 polish.** 22 findings. Source and existing test review only. No app launch or new tests.

Five most worth fixing:

- H1. Catalogue content can stay unchanged for an entire multi-day session.
- H2. Refresh does not revalidate successfully resolved next-episode lookups.
- H5. Offline spotlight chooses the oldest history entry for a series.
- H8. A pending Continue request can interrupt an unrelated later viewing decision.
- H14. One failed series lookup silently removes that series from release discovery.

## Launch, loading and reconnecting

### H1 — Catalogue rows stay stale while the app stays open (painful)

**Steps:** Leave Sentorr open in the tray for several days, then return to Home.
**Happens:** Trending, new releases, popular and genre shelves retain their original results. Even the dates used to define the new-release window were calculated on the original fetch. HTTP cache expiry does not rerun a provider.
**Expected:** Returning after days gives reasonably current discovery content.
**Cause:** `lib/home/catalog_rows.dart:27,72` (CatalogRow.fetch, catalogRowProvider) uses retained FutureProviders. `lib/ui/pages/home/home_page.dart:88,101` (_reload, build) invalidates on pull or observed reconnect, with no elapsed-time or foreground trigger. ReleaseAlerts refreshes series updates only.
**Confidence:** confirmed by reading.
**Fix direction:** Refresh stale catalogue providers on foreground and periodically while Home is active, retaining usable results. M.

### H2 — Refresh can leave Continue Watching stuck on an old next-episode result (painful)

**Steps:** Finish an airing show's last available episode. Stay on Home until another episode airs. Pull to refresh.
**Happens:** The catalogue reloads, but a successfully resolved per-series pickup result can persist as caught up or as stale metadata. New in your series can independently learn of the release. Failed network lookups are a different case: ReconnectReloader invalidates them on reconnect, and failed cards can be retried individually.
**Expected:** Refresh updates the next playable episode too.
**Cause:** `lib/ui/pages/home/home_page.dart:88` (_reload) invalidates the synchronous continueWatchingProvider but never the pickUpProvider family. `lib/home/continue_rows.dart:49` (continueRowsProvider) retains subscriptions to individual pickups. `lib/titles/pick_up.dart:75-128` (pickUpProvider) has no clock, online or seriesUpdates dependency. `lib/following/release_alerts.dart:87` (ReleaseAlerts._check) invalidates only seriesUpdatesProvider. Saved next metadata can also bypass pickup resolution. `lib/shared/net/reconnect.dart:19-44` (ReconnectReloader) tracks unanswered request errors, so it does not repair this successful-but-obsolete result.
**Confidence:** confirmed by reading.
**Fix direction:** Revalidate unresolved or caught-up pickup results on release refresh/reconnect, including cached results where appropriate. M.

### H3 — Pull to refresh finishes before most shelves finish (annoying)

**Steps:** Pull down on a phone on a slow connection, with several failed genre shelves.
**Happens:** The spinner waits for featuredTitlesProvider alone. Other requests can still be running. A trending failure also propagates through RefreshIndicator's future while the shelf has its own error state. Fresh disk-cache hits can reproduce the same data on retry.
**Expected:** Refresh has a meaningful completion state and requests renewed data.
**Cause:** `lib/ui/pages/home/home_page.dart:79-97` (_refresh, _reload); `lib/home/catalog_rows.dart:27-68` (fetch) uses normal cache reads, `lib/shared/net/cache_tiers.dart:38-50` (cachedRequest) requires refresh:true to bypass a fresh entry.
**Confidence:** confirmed by reading.
**Fix direction:** Track a refresh generation covering all visible data and explicitly request fresh results for manual refresh; handle errors through existing shelf states. M.

### H4 — Offline Home can remain in online browsing mode until a request fails (annoying)

**Steps:** Open Home with warmed caches, disconnect Wi-Fi, then browse without triggering network requests.
**Happens:** Home still presents online shelves and hides its offline downloads entry point. This can also happen at launch while cached responses are fresh. Real failed API requests do trigger a probe even when the cache provides fallback, so this is bounded by the next failure.
**Expected:** Home adapts promptly when the device loses connectivity.
**Cause:** `lib/shared/net/online.dart:24-65` (OnlineNotifier.build, _probe) deliberately assumes online and probes only on failures or while already offline. `lib/shared/net/net.dart:73-75,108-115` (NetworkClient, buildDio) confirms failure notification precedes cache fallback. `lib/ui/pages/home/home_page.dart:140` (_list) chooses entirely different sections from that flag.
**Confidence:** confirmed by reading.
**Fix direction:** Recheck on connectivity changes or foreground after an appropriate interval, and keep downloaded access readily available. M.

## Offline and downloaded viewing

### H5 — Offline spotlight can play an old episode instead of the one you reached (broken)

> **Correction on review:** raised from painful. History is newest first and the map keeps the last entry per series, so the oldest watched episode always wins once more than one is in history. Continue Watching on the same page picks correctly.

**Steps:** Download S1E1–E5; finish E1 and E2 and leave E3 partway through. Disconnect and play the series from the offline spotlight.
**Happens:** The selection can start E2 rather than E3. The history map overwrites the newest entry with the oldest for each series; _next then advances from that old entry. If only earlier episodes remain downloaded it can also wrap to the first.
**Expected:** Select the latest relevant downloaded episode, with an explicit replay if all available episodes were seen.
**Cause:** `lib/home/downloaded.dart:51-55,78-89` (offlineSpotlightProvider, _next); `lib/watching/notifier.dart:79` (WatchHistoryNotifier.record) prepends each newest entry, and `lib/watching/repository.dart:53-54` (load) restores descending history order. The collection grouping in this file is concurrent work; this finding concerns the existing series branch.
**Confidence:** confirmed by reading.
**Fix direction:** Use the same episode selection and completion inputs as Continue Watching, then choose among downloaded files. S.

### H6 — Offline Home omits unstarted media on reachable paired devices (annoying)

> **Correction on review:** lowered from painful. It needs a paired device in reach with no internet, and Downloads still shows its files.

**Steps:** Pair a desktop holding completed movies, leave a phone with no local downloads, disconnect internet but keep the LAN connected. Open Home.
**Happens:** Home says Nothing downloaded yet, even though the phone may play movies from the desktop. Only already-known Continue Watching rows or active handoffs can use a peer; the Downloaded shelf and spotlight use device-local library entries exclusively. Downloads is the workaround.
**Expected:** The offline landing includes playable nearby holdings or a clear route to them.
**Cause:** `lib/ui/pages/home/offline_notice.dart:17,91-98` (OfflineNotice); `lib/home/downloaded.dart:16-33,41-55` (finishedDownloadsProvider, playableOfflineProvider, offlineSpotlightProvider); `lib/ui/pages/home/downloaded_shelf.dart:25` (DownloadedShelf); `lib/sync/elsewhere.dart:74-90` (elsewhereProvider) already supplies reachable holdings.
**Confidence:** confirmed by reading.
**Fix direction:** Account for reachable completed peer media in offline discovery and distinguish where it lives. M.

### H7 — A short offline page has no usable pull-to-recheck gesture (annoying)

**Steps:** Launch offline on a phone with nothing downloaded and no history, then pull down after enabling Wi-Fi.
**Happens:** The short page has no scroll extent and the RefreshIndicator cannot start a drag with default scroll physics. Reconnection still checks every five seconds once offline, so this is a missing manual recovery path during a probe.
**Expected:** Pull to check works even on an empty page.
**Cause:** `lib/ui/pages/home/home_page.dart:127,141-175` (_list, RefreshIndicator) lacks AlwaysScrollableScrollPhysics. Flutter SDK `widgets/scroll_physics.dart:218-226,959` (shouldAcceptUserOffset) distinguishes the empty default from always-scrollable.
**Confidence:** confirmed by reading. Verify gesture on Android with the actual empty layout.
**Fix direction:** Enable always-scrollable vertical physics for this refresh surface. S.

## Continuing playback

### H8 — A slow Continue request can launch after you have chosen something else (painful)

**Steps:** Press a hero Continue action while its next-episode metadata is resolving. Move to another title or start an readily available movie before that resolves.
**Happens:** The original request can still start a new launch or open the old title after the later choice. Two pending requests are resolved in completion order, and the slower one can replace the faster launch.
**Expected:** A navigation or newer playback decision supersedes the older unresolved request.
**Cause:** `lib/ui/shared/play_route.dart:28-52` (playOrPickUp) captures launch/routes before awaiting pickup and intentionally allows the card to disappear. It has no intent generation. `lib/player/launch.dart:89-99` (start) restarts any current launch. `lib/ui/components/pick_up_button.dart:50-60` (PickUpButton) allows pressing during its skeleton state.
**Confidence:** confirmed by reading. This is distinct from the known swallowed lookup failure.
**Fix direction:** Track playback intent before asynchronous resolution and reject superseded results. M.

### H9 — Failed next-episode cards have no direct route to the series (annoying)

**Steps:** Have several followed series, one with no saved next episode and a failed lookup. Try opening that series from its Continue Watching card to choose manually.
**Happens:** The card provides Retry episode lookup and a plain title. During loading there is no control at all. Other Continue cards have independent title links.
**Expected:** The pending/error card lets the viewer open the known series immediately.
**Cause:** `lib/ui/pages/home/continue_pending_card.dart:18-54` (ContinuePendingCard) only builds a retry button and CardTitle; `lib/ui/pages/home/continue_shelf.dart:82-109` (ContinueWatchingShelf) supplies title links only after an entry exists.
**Confidence:** confirmed by reading.
**Fix direction:** Keep the title navigation available independently of lookup state. S.

### H10 — A saved next episode can survive later changes to what the viewer marked watched (annoying)

> **Correction on review:** lowered from painful. It only follows marking an earlier season unwatched while a next episode is saved.

**Steps:** Finish an episode so an upcoming card is cached. Mark a previously watched season unwatched from its title page, leaving the furthest episode unchanged and still seen, then check Home.
**Happens:** Home can keep the cached next episode past the furthest point, even though earlier episodes were explicitly marked unwatched. The Home provider bypasses the pickup path that knows about explicit season resets.
**Expected:** Home follows the current watch standing, including a reset season.
**Cause:** `lib/home/watch_activity.dart:37-49` (continueWatchingProvider) accepts saved next when the reached episode is seen; `lib/home/continue_rows.dart:45-49` (continueRowsProvider) skips pickup if that row exists. `lib/titles/pick_up.dart:52-61,111-116` (pickUpFor, pickUpProvider) deliberately handles seasonWatches and avoids cached pickup in that case. `lib/following/marking.dart:88-103` (unmarkedSeason) retains reached.
**Confidence:** confirmed by reading, for a reset of a season before the currently reached season. Excludes the separate title-page stale resume issue.
**Fix direction:** Share the cache validity rules for Home and pickup, including explicit season reset state. S.

### H11 — Continue Watching can advertise a fresh episode that actually resumes partway through (annoying)

**Steps:** Watch a later episode, then rewatch an earlier episode and stop partway. Explicitly reset that earlier season so pickup selects its first unseen episode, which has a saved partial position.
**Happens:** The resulting card says Next episode, with zero progress and guessed metadata runtime; starting it can resume at the existing per-episode watch position.
**Expected:** The card represents the actual resume state of the episode it opens.
**Cause:** `lib/home/continue_rows.dart:58-67` (continueRowsProvider) synthesizes a zero-position WatchEntry for any pickup item that was not already selected by the furthest-history rule in `lib/watching/notifier.dart:172-196` (inProgressEntries). `lib/ui/shared/play_route.dart:65` (resume) plays the item; `lib/watching/notifier.dart:83-91` (resumePoint) consults per-item history independently.
**Confidence:** confirmed by reading of the conditional path. Verify with a reset season for which standingOf actually returns that episode.
**Fix direction:** Use the selected episode's actual entry where available and distinguish an explicit restart from a resume. S.

### H12 — Pending and caught-up shows can leave a misleading empty Continue heading (polish)

**Steps:** Finish a series, then set it aside as paused or dropped; have no other active progress.
**Happens:** Continue watching still shows No episodes waiting to continue when any nonmanual followed record exists, even if all such shows are excluded from Continue. The message has the geometry of a full landscape shelf. With an entirely new user the row correctly disappears.
**Expected:** Hide an empty shelf when there is nothing relevant, or explain the caught-up state.
**Cause:** `lib/ui/pages/home/continue_shelf.dart:63-73` (ContinueWatchingShelf) tests all nonmanual follows, without continueHiddenProvider. `lib/ui/pages/home/async_shelf.dart:87-95` (AsyncShelf) creates message and fixed-height shelf.
**Confidence:** confirmed by reading.
**Fix direction:** Base empty presentation on eligible follows and compact empty-state geometry. S.

## New episodes and seasons

### H13 — A new episode disappears from the releases shelf after a brief sample (annoying)

**Steps:** Be caught up with a weekly show. Start its newly released episode, watch enough to record progress, stop.
**Happens:** The release disappears although most of the episode remains. The return-season card similarly disappears when the first episode is reached. Continue Watching normally takes over, but there is no new-release context there.
**Expected:** A release stays identifiable until watched, or the transition to Continue is clear.
**Cause:** `lib/following/releases.dart:6-10` (isNextFor) rejects reached >= update.number; `lib/home/series_updates.dart:78-82` (newSeasonsProvider) rejects reached in the new season. Tests in `test/home/series_updates_test.dart` deliberately assert a return disappears at 40% of episode one.
**Confidence:** confirmed by reading; deliberate.
**Fix direction:** Consider an in-progress release label or preserve recent-release context on the Continue card. S.

### H14 — A partially failing release refresh silently omits shows (annoying)

> **Correction on review:** lowered from painful. The gap lasts until the next check, and Continue Watching still covers the series.

**Steps:** Follow several currently airing shows, one of which has a temporarily failing episode endpoint while the others resolve. Browse New in your series.
**Happens:** The failed show is omitted entirely. Successful results make the UI report normal data and potentially no releases; there is no per-show retry or warning. The caught exception is logged, so the global unexpected-error handler is not reached. All failures do produce an inline retry.
**Expected:** Keep successful shows and identify that some series could not be checked.
**Cause:** `lib/home/series_updates.dart:27-46` (seriesUpdatesProvider) catches each error, records only one failure, and throws only if found.isEmpty. `lib/ui/pages/home/home_shelves.dart:136-145` (NewEpisodesShelf) sees only the successful list.
**Confidence:** confirmed by reading.
**Fix direction:** Return partial results with failed series IDs and a retry for those checks. M.

### H15 — A single slow series delays the whole releases shelf (annoying)

**Steps:** Follow many series, then launch on a connection where one series takes several metadata pages or a timeout.
**Happens:** Even an instantly cached returning season waits for every other series lookup. Long seasons really are paginated; the request count includes prior-season finale lookups, with four per-host connections by default.
**Expected:** Available releases become usable as other checks complete.
**Cause:** `lib/home/series_updates.dart:28-42` (seriesUpdatesProvider) awaits Future.wait across all shows; `lib/following/latest_episode.dart:64-99` (latestEpisode), `lib/following/season_episodes.dart:14-31` (seasonEpisodes), `lib/shared/net/net.dart:87,107-126` (buildDio).
**Confidence:** confirmed by reading of the all-results barrier; delay depends on network/history.
**Fix direction:** Publish per-series results incrementally, keeping previous known rows while refreshing. M.

### H16 — A recently concluded series can fall out of release discovery at New Year (annoying)

**Steps:** Follow a show that ended in December, leave its recently aired finale unwatched, and open Home in January.
**Happens:** The series is excluded before the 45-day new-episode or 120-day new-season windows are evaluated. A finale from yesterday can disappear overnight. Continue still offers episodes.
**Expected:** Recent released episodes stay within their advertised relevance windows across the calendar year.
**Cause:** `lib/home/series_updates.dart:22-25` (seriesUpdatesProvider); `lib/following/release_alerts.dart:59-63` (ReleaseAlerts._check) uses the same end-year cutoff. `lib/home/series_updates.dart:49-82` (_within, newEpisodesProvider, newSeasonsProvider).
**Confidence:** confirmed by reading, when stored endYear is known.
**Fix direction:** Include last year's ended shows where the latest release may still fall in the relevance window. S.

## Spotlight, browsing and other input

### H17 — The spotlight rank can disagree with the trending row (polish)

**Steps:** Trending results include a watchable title without a poster in one of the leading positions. Compare the hero's rank with the Trending now card.
**Happens:** The hero skips posterless titles and renumbers the remaining titles from one, so the third-ranked title can be labelled #2.
**Expected:** Rank matches the same chart.
**Cause:** `lib/home/catalog_rows.dart:82-86` (featuredTitlesProvider) filters then takes five; `lib/ui/pages/home/featured_section.dart:38` (FeaturedSection) displays filtered index + 1; `lib/ui/pages/home/home_shelves.dart:69-72` (CatalogShelf) uses the original row index.
**Confidence:** confirmed by reading; depends on posterless results.
**Fix direction:** Preserve the original chart rank alongside featured entries. S.

### H18 — Slow, deliberate phone swipes cannot switch the hero (annoying)

**Steps:** On a phone swipe the spotlight slowly across most of its width, then release with little velocity. Tap the dots as an alternative.
**Happens:** The swipe does not change titles and pauses rotation on pointer down. The compact touch dots are noninteractive (assistive technology can change their semantic value). You must fling faster to proceed.
**Expected:** A sufficiently long drag switches the featured title, with an accessible visible fallback control.
**Cause:** `lib/ui/pages/home/spotlight_gestures.dart:20-36` (SpotlightGestures) checks only final velocity >= 200; `lib/ui/pages/home/spotlight.dart:94-114` (Spotlight) enables indicator mode on compact touch; `lib/ui/pages/home/spotlight_pager.dart:57-70` (SpotlightPager) renders dots without tap targets.
**Confidence:** confirmed by reading. SDK drag end details report release velocity, so distance alone cannot pass this check.
**Fix direction:** Accept a distance threshold as well as velocity, and make the paging affordance discoverable. S.

### H19 — The last few cards in a row cannot lead to more results (annoying)

**Steps:** Browse a genre shelf or More like to the end and want another matching title.
**Happens:** Scrolling stops after up to 24 returned results (30 trending). There is no See all or next page. Search is a separate destination that requires reconstructing the filters and cannot repeat the recommendation query. Planned already has a functional See all.
**Expected:** A route to the rest of the matching catalogue/recommendations where the API has more.
**Cause:** `lib/home/catalog_rows.dart:27-39` (CatalogRow.fetch) discards page cursor; `lib/home/more_like.dart:64-70` (moreLikeProvider) does the same. `lib/ui/pages/home/home_shelves.dart:60-99,113-121` (CatalogShelf, MoreLikeShelf) supplies no header action.
**Confidence:** confirmed by reading; deliberate bounded discovery rows.
**Fix direction:** Provide a matching catalogue destination or fetch further pages on demand, preserving the filters and seed. M.

### H20 — A horizontal arrow can remain unavailable when a loaded row grows under a stationary mouse (annoying)

**Steps:** Hover a short shelf that currently fits. Keep the pointer there as items arrive or a live list grows beyond the viewport.
**Happens:** The forward arrow can remain hidden because edge state only updates on scroll-controller notifications and mouse entry. The user can move out and back or scroll by another method.
**Expected:** Arrow availability updates with content dimensions.
**Cause:** `lib/ui/components/shelf.dart:79-101,167-203` (_ShelfState._updateEdges, build) has no ScrollMetricsNotification or post-layout update. Flutter SDK scroll controller notifications cover position changes; viewport/content dimensions are delivered separately as ScrollMetricsNotification.
**Confidence:** confirmed by reading for a dimension-only change with no pointer-region change; verify stationary pointer on a growing Planned shelf.
**Fix direction:** Update arrow state on scroll metrics changes. S.

### H21 — Recommendations can change their entire theme while you are browsing (annoying)

**Steps:** Keep Home visible with a mini player, or have another paired device record a different recent title while you browse More like.
**Happens:** The recommendation seed is recalculated whenever the ordering of the three most recent titles changes. It can replace the heading and all cards while Home is open, despite the comment saying the seed changes between launches.
**Expected:** Keep the seed stable for a browsing session or deliberately refresh the row with an identifiable transition.
**Cause:** `lib/home/more_like.dart:15-17,21-45` (_draw, _watchedProvider, moreLikeSeedProvider) keeps a random integer but uses it against a changing ordered list. `lib/ui/pages/home/home_shelves.dart:111-120` (MoreLikeShelf) renders the current seed.
**Confidence:** confirmed by reading. The seed can remain the same for some random draws or order changes.
**Fix direction:** Preserve a seed ID until an intentional refresh, or postpone replacements while browsing the row. S.

### H22 — A continuity offer can do nothing if its device disappears just before selection (annoying)

**Steps:** Start playback on a paired device, see Continue here on Home, then disconnect or unpair that device before the next poll updates the card. Press Continue here.
**Happens:** If the route or fingerprint is already gone, the transfer returns before setting a loading/error state. The offer later disappears through polling; the user has no indication whether the handoff was attempted. Subsequent transfer failures do display an inline error.
**Expected:** Explain that the device is no longer reachable and refresh the offer.
**Cause:** `lib/sync/continuity/notifier.dart:58-59,118-127` (ContinuityOffers._schedule, ContinuityTransfer.take) polls every three seconds and silently returns on missing route/fingerprint; `lib/ui/pages/home/continuity_card.dart:32-39,76-83` (ContinuityCard) shows errors only from transfer state.
**Confidence:** confirmed by reading of the stale-route condition.
**Fix direction:** Publish a specific unavailable-device state and refresh stale offers on selection. S.

## Needs checking in the running app

- With TV D-pad and keyboard, move right from the last mounted card of a shelf. Shelf uses zero scroll cache extent and no explicit row navigation. Flutter directional traversal searches mounted focus nodes, and Interactive.ensureVisible only runs after focus is acquired. Check whether a partially visible next tile is always built, whether focus can escape to another row, and whether returning vertically restores that row's earlier card. Test at widths that fit an exact number of tiles.
- While a live shelf reorders (history sync or Planned addition), hold focus on a card and press Select after insertion. Shelf wraps tiles in unkeyed Reveal and SizedBox, and ListView.separated has no findItemIndexCallback. Check keyed versus non-keyed cards, focus relocation and actual activation. Flutter scroll_view.dart documents the index callback as necessary to map existing children to changed indices.
- On a large TV and an ultrawide desktop, test horizontal scroll paging: ContentInsets caps the central column and shelves use the whole window. The arrow step is viewport minus twice the gutter, so it moves one content-column width even when more cards are visible. Verify how many new tiles appear per click.
- With large text, long recommendation seed names, multiword genre labels and a short viewport, inspect wrapping of shelf headers, title/link ellipses, play button and progress overlay. HeroFrame has a minimum height and can expand, so a fixed-height clipping claim is unwarranted; landscape cards use text-scaled fixed row geometry.
- Check the hero on touch just as it rotates, especially if the finger arrives during the AnimatedSwitcher transition. FeaturedHero renders outgoing and incoming copy together, and artwork switches independently; verify whether a tap can hit the outgoing action while new artwork is visible. Also test a long press, pointer exit, reduced-motion toggle while the hero timer is already running, and one-result to multi-result refresh.
- Pull to refresh after a shelf error, and measure the position of a visible row during reconnect and when an earlier empty shelf becomes populated. HomeSection uses exact sliver extent correction for preceding sections, but switches entire online/offline section sequences by positional index. Check that the current visible row is meaningful after the switch. Do not assume the ordinary layout-jump issue persists.
- With a bottom-right docked mini player, scroll to the last poster on the Horror shelf or final offline download. Home's bottom padding is only twice the gutter. Test whether the last controls can scroll clear at each corner, on desktop and phone. Dragging the mini player is an available workaround; title audit T23 covers the analogous title-page overlap.
- Check offline spotlight and downloaded-card playback with a valid local file and an episode whose queue metadata isn't cached. The entry points use ordinary play requests. Launch._item has an immediate-item path and a downloadedQueue fallback (lib/player/launch.dart:350-369); _run also prioritizes verified local then peer reuse. Verify that the actual playback initialization succeeds on each offline platform. Missing-file fallback is already covered by the player/downloads audits.
- Confirm the ordinary mouse wheel scrolls vertically while Shift+wheel and horizontal trackpad input scroll the shelf. Flutter's scrollable.dart uses axis-specific deltas and modifier-based flipping for physical mouse wheels; no custom Home wheel handler is present.
- Capture actual catalogue responses to assess repeated titles, unreleased films in genre/trending rows, and whether the first 24 recommendations become mostly filtered already-watched entries. The filters permit these cases, but no live data was used to establish prevalence.

## Checked and fine

- First online launch with no history or lists still has the public catalogue and spotlight. Planned, More like, and personal shelves hide when empty. No fabricated viewing state.
- Home's top-level navigation preservation has changed since the known issue list. AppShell uses FadePageStack (lib/ui/components/page_stack.dart) to keep visited destinations mounted, and opens title/person routes above them. Ordinary Back from a title no longer inherently recreates Home. Title/person route-to-route state and breakpoint transitions are separate cases. Re-tapping Home still just calls go and closes routes, without resetting the scroll controller.
- Individual catalogue errors have Retry and independent providers. ReconnectReloader also retries providers that failed due to unanswered network requests. Trending and Featured deliberately share a provider, so either retry reloads both. Skeleton/error shelf geometry stays fixed. HomeSection has explicit extent corrections and test/ui/home_section_test.dart covers changes before a visible section.
- Known Continue cards are shown immediately while other series resolve; test/home/continue_rows_test.dart covers independent pending/retry cards, caught-up removal, and hiding paused/dropped/planned titles.
- Continue card artwork plays, series title opens details, episode name opens the specific episode route. Home's releases cards have series and episode links too. Pending cards differ as H9 describes. The known lack of Home removal remains: ContinueWatchingShelf defaults editable:false. Lists has an editable variant.
- Movies remain in history until 93% watched, episodes transition at 90%; 30 seconds is the first-entry threshold. Credits treatment is intentionally documented, and starting earlier episodes does not reduce the furthest reached state. Known rewatch inconsistency and implicit preceding-episode marking are already in the title/known issue list.
- Due-episode resolution filters dates and follows all episode pages, rejecting repeated cursors. Announced future seasons fall back to the last aired season. The missing-date skip and Pacific-day convention are covered in title T5/T11.
- New-season recognition requires preceding finale seen and a recent premiere; latest-episode recognition requires previous episode seen. Combined shelf deduplicates by series ID. Existing test/home/series_updates_test.dart checks these rules, including a viewer far behind and a season drop. A release check runs after one minute and every three hours, including tray operation; do not assume the new-release shelf never refreshes.
- Planned's See all writes ListsSection for the exact status before navigating to Lists. There is no no-op retry in normal operation because its items are synchronous AsyncData.
- Recommendations filter watched IDs, including watched followed series, but exclude manual-only follows from viewing history. Genre shelves apply a vote floor, and popular movies and new releases have release-through dates. General catalogue rows intentionally include watched and planned titles and can overlap.
- Downloaded shelf is intentionally offline-only. Its cards play the exact item, and locally finished rows are derived from live library/download state. Continue can also use reachable completed peer holdings by exact ID. Paired handoff disables its buttons during transfer and reports subsequent errors including the possibility of the source having been paused.
- Spotlight pauses on hover, descendant focus and touch-down; pager buttons and reduced-motion checks are implemented. Hero details is the artwork/card action and playback has its own nested action. Explicit caught-up button opens details. The previously known playOrPickUp failed lookup is still caught, while hero can show Retry continue through PickUpButton.
- No desktop refresh button, multiselect or right-click menus found; those were explicitly excluded. Hover/long-press menu behavior belongs to previews.md.

## Deliberate behaviour worth reconsidering

- Online is a failure-driven reachability state to avoid unnecessary probes on fresh cache hits. H4 describes the resulting delay in offline mode.
- The offline view concentrates on locally downloaded media. H6 describes the paired-device discovery gap; the shelf also has no online counterpart even when there are ready downloads.
- Auto-rotation resumes after hover/focus exit or a successful swipe. There is no explicit persistently visible pause toggle, and touching anywhere freezes it until changing slides. H18 describes the phone gesture consequence.
- Credits thresholds, one furthest episode per series, and the new-release shelf's latest-only rule intentionally simplify discovery. Watching one episode behind the latest can cause the releases shelf to omit the entire series, even when both episodes were recently released. Continue is the general backlog surface. The episode and season thresholds are hard-coded 45 and 120 days.
- Public rows are bounded samples and can repeat titles across genres, Trending and Featured; H19 concerns what happens on reaching the sample's end. Recommending more than one seed or filtering all public rows by viewing status would be product choices.
- No specific findings about collection suggestions or grouped offline downloads are asserted here because that code is being edited in another session.
