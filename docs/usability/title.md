# Title page usability audit

## Summary

27 new findings: 1 broken, 8 painful, 17 annoying, 1 polish. Two more (T2, T20) repeat earlier ones. Source and existing test review only, with no app launch or source changes. Findings describe the paths present in the working tree at the time of review. The concurrent collection and group download work is excluded from conclusions about those implementations.

Five most worth fixing:

- **T1** Episodes and Caught up can do nothing when the episode section is outside the layout cache.
- **T3** Returning to a season can keep showing obsolete episodes indefinitely.
- **T5** Continue can skip released episodes that have no IMDb date.
- **T8** Watching can be saved without actually establishing a follow, leaving notifications and automatic downloads unavailable.
- **T11** The title page can claim an episode has aired while the bulk action excludes it.

## Opening a title and getting to its episodes

### T1 — Episodes and Caught up can do nothing on a short viewport (painful)

- **Steps:** Open a series with a tall hero and cast shelf on a phone or short desktop window. Once details load, press Episodes or Caught up from the top of the page.
- **Happens:** If the episode section is outside the ListView layout cache, the button returns immediately. Manually scrolling down works, but the shortcut to the section fails in exactly the layout where it is most needed.
- **Expected:** Jump to the episode header regardless of its current layout state.
- **Cause:** `lib/ui/pages/title/title_page.dart:57` `_showEpisodes` returns on a null `_episodesKey.currentContext`; the ListView at line 213 lays children out lazily. `_seekEpisodeSection` at line 67 already deals with that problem for deep links, but is not called by either shortcut. Flutter's `widgets/scroll_view.dart` ListView child lifecycle explicitly confirms that offscreen list child elements are created lazily and destroyed when scrolled away.
- **Confidence:** Confirmed by reading.
- **Fix direction (M):** Use a section navigation mechanism that can bring an unbuilt section into layout, then align its header. Share it with deep linking.

### T2 — A new-episode notification leaves the viewer to find the episode (duplicate)

> **Correction on review:** already on the known list: notifications do not carry the episode or item to open. The cause here is useful detail.

- **Steps:** Receive a notification naming a new episode or a returning season, then tap it after watching several earlier episodes or while its series page is already open.
- **Happens:** The page opens at its normal pickup season, or stays where it already was. The exact release named by the notification is lost. If there is no longer a matching follow record, the tap only brings the window forward.
- **Expected:** Open the advertised season or episode, with a meaningful fallback if the record was removed.
- **Cause:** `lib/following/release_alerts.dart:113` `_notify` sends the episode name/number in the body; `lib/notifications/notification_service.dart:37` `SeriesTarget` and line 186 `showNewEpisode` store only a series ID. `lib/ui/components/notification_taps.dart:39` `_open` resolves that ID through followed records and calls `openTitle` without either season or episode ID. `lib/ui/shared/title_route.dart:42` `OpenRoutesNotifier.open` ignores an ordinary open of the currently displayed title.
- **Confidence:** Confirmed by reading.
- **Fix direction (M):** Include destination identity in new notification payloads and use the existing episode route. Keep backward compatibility with old payloads.

### T3 — An old season listing can survive a revisit and new releases indefinitely (painful)

- **Steps:** Open a currently airing season, load its last available page, leave, and return after IMDb adds another episode. Also try this after reconnecting from a successful cached offline response.
- **Happens:** The old episode list remains. An updated title-details response can advertise a greater episode count while the season remains unchanged. Even closing the title and visiting it again does not fetch that season. An initially empty successful season is particularly unhelpful because there is no Show more or Retry control.
- **Expected:** The next visit or a release update should reconcile the visible listing with current catalog data without making the viewer restart the app.
- **Cause:** `lib/titles/episodes.dart:38` `seasonEpisodesProvider` is a non-auto-disposed notifier; `SeasonEpisodesNotifier.build` fetches once. `loadMore` requires a cursor, `retry` is only linked from errors, and there is no invalidation of this family in the app. The existing release-check service refreshes `seriesUpdatesProvider`, leaving this family untouched (`lib/following/release_alerts.dart:87`). `lib/shared/net/reconnect.dart:25` `ReconnectReloader` only sees thrown provider failures, whereas `_fetch` records errors in ordinary state and successful stale responses are not failures.
- **Confidence:** Confirmed by reading.
- **Fix direction (M):** Keep the pages for fast switching but revalidate against freshness/release changes and provide an explicit reload for empty and exhausted results.

### T4 — Scrolling away from episodes can reset the selected season within the very same page (annoying)

- **Steps:** Select season 3 with the mouse or touch, scroll far down through recommendations/reviews or back to the hero until the episodes section is outside the layout cache. Scroll to Episodes again.
- **Happens:** Season selection can return to the route/pickup season, despite the underlying episode data being retained. The same applies to Show all in the side cast column. This requires actually leaving the layout cache, and a focused descendant can keep the section alive for longer.
- **Expected:** Keep selection and expansion within the current title visit.
- **Cause:** `lib/ui/pages/title/title_page.dart:213` uses a lazy ListView; `lib/ui/pages/title/title_episodes.dart:37` `_TitleEpisodesState` stores `_season` and `_picked` locally with no keepalive request. `lib/ui/pages/title/cast_column.dart:28` stores `_all` locally. Flutter `widgets/scroll_view.dart` child lifecycle and `rendering/sliver_multi_box_adaptor.dart` `_destroyOrCacheChild` confirm that an offscreen child without keepalive is destroyed; `RevealMemory` preserves animation memory only. This differs from the already-known Back navigation issue.
- **Confidence:** Confirmed by reading; exact scroll distance varies with cached extent and focus.
- **Fix direction (S):** Own the selected season and cast expansion in the page state, or keep the relevant section alive throughout the visit.

## Choosing what to play

### T5 — Continue can jump over a released episode with a missing air date (broken)

- **Steps:** Watch S1 E1 in an older show whose E2 is undated on IMDb and whose E3 is dated in the past. Open the title and use Continue.
- **Happens:** Continue offers E3, silently skipping E2. If all remaining episodes are undated, the page says Caught up. E2 is individually playable in the episode list and is even included by season download when a later dated episode has aired.
- **Expected:** A missing date in an otherwise released season should not cause a gap in sequential viewing or a false Caught up claim.
- **Cause:** `lib/titles/pick_up.dart:70` `pickUpFor` calls `dueEpisodes`; `lib/following/due_episodes.dart:38` skips every null `airDate`. By contrast, `lib/library/season_download.dart:160` `airedEpisodes` deliberately infers an undated episode is out when a later episode has aired. `lib/ui/pages/title/episode_list.dart:129` allows individually playing undated rows.
- **Confidence:** Confirmed by reading.
- **Fix direction (M):** Share the inference for historical missing dates with pickup and distinguish unknown future availability from confirmed caught up.

### T6 — An unfinished episode still says Resume after its season is marked watched (painful)

- **Steps:** Pause S1 E4 (the last aired episode of the season) partway, return to its title page and mark season 1 watched (for example after finishing on another service). Reopen the title.
- **Happens:** The row can say Watched while the hero says Resume S1 E4, if E4 remains the furthest episode. Pressing Resume uses the saved timestamp. The user must manually select the next episode to continue. This also applies to a synced followed-state update marking the same episode seen while local partial history remains.
- **Expected:** The explicit newer watched state should take precedence for pickup. Retain old timestamps for history when appropriate.
- **Cause:** `lib/lists/mark_watched.dart:57` `SeasonMarker.mark` updates following records, leaving watch history untouched. `lib/titles/pick_up.dart:131` `localPickUp` returns a resume whenever the history episode position is at or beyond `followed.reached`, without checking `followed.seen(at)`. `lib/watching/notifier.dart:83` `resumePoint` uses the watch history entry alone.
- **Confidence:** Confirmed by reading.
- **Fix direction (M):** Reconcile explicit, revisioned seen state with partial viewing history when choosing pickup and resume position.

### T7 — Pressing Play for the title already playing launches it again (painful)

- **Steps:** Start a movie or episode, dock the player, open its title through the player heading/queue, then press the hero Play/Resume or its episode row.
- **Happens:** The hero has no Return to player state, the current row has no Now playing indication, and the action starts a fresh launch for the same item, potentially resolving a torrent or replacing the current queue/session. There is no identity check in the launch or session entry point to expand the existing player instead.
- **Expected:** Show which episode is playing and offer to return to that player. Require an explicit restart to relaunch.
- **Cause:** `lib/ui/pages/title/title_page.dart:143` wires `PickUpButton` directly to `playOrPickUp`; `lib/ui/pages/title/episode_list.dart:138` constructs `EpisodeRow` without `selected`, though `lib/ui/components/cards/episode_row.dart:49` supports Now playing. `lib/ui/shared/play_route.dart:28` calls `launch.start`; `lib/player/launch.dart:89` `start` restarts preparation and `lib/player/session.dart:119` `play` always replaces session state.
- **Confidence:** Confirmed by reading. Exact disruption to the native stream depends on player reconciliation.
- **Fix direction (M):** Compare the intended item with the active session and expand it; surface active episode state in the hero and list.

### T26 — Play resumes a removed movie at its old timestamp (annoying)

- **Steps:** Pause a movie partway, remove it from lists, open its title and press the newly labelled Play button expecting to watch from the beginning.
- **Happens:** The list removal suppresses Resume as intended, but playback still opens at the saved resume location. The title label and actual start position differ. Seeking to the beginning works after playback opens.
- **Expected:** Either label the action as resuming or explicitly offer starting over when the resume prompt is suppressed.
- **Cause:** `lib/titles/pick_up.dart:79` `pickUpProvider` returns null for removed titles; `lib/ui/shared/play_route.dart:49` sends a normal PlayTitle; `lib/player/engine_provider.dart:44` always calls history.resumePoint when opening an item and line 57 supplies it as the start. `test/lists/removed_viewing_test.dart:114` deliberately preserves history and asserts the Play label, without testing this resulting start position.
- **Confidence:** Confirmed by reading.
- **Fix direction (S):** Make the playback intent explicit when a suppressed pickup is invoked, and describe the actual operation on the button.

### T28 — Rewatching a finished series still leaves the hero at Caught up (painful)

- **Steps:** Complete an ended series. Select Rewatching in its title menu, start season 1 episode 1 manually, pause halfway and reopen the title page.
- **Happens:** The hero still directs the viewer to the caught-up episode list in the last reached season. During a rewatch of early episodes, saved positions can exist, yet pickup ignores them because the historical furthest episode still wins. The viewer has to locate each rewatched episode manually when returning.
- **Expected:** Preserve the original watched record while following the active rewatch's own position and offering to resume it.
- **Cause:** `lib/lists/notifier.dart:62` sets Rewatching as a list status with no rewatch position. `lib/following/models.dart:112` `watched` intentionally retains furthest progress when replaying an earlier episode; `lib/watching/notifier.dart:172` `inProgressEntries` picks furthest numbered episodes before filtering finished ones. `lib/titles/pick_up.dart:75` `pickUpProvider` watches this furthest history and followed state, without differentiating Rewatching, so completed original progress resolves to Caught up. The existing rewatch tests (`test/lists/lists_test.dart:119` and `test/following/intent_regressions_test.dart:248`) verify classification/counting rather than pickup during a replay.
- **Confidence:** Confirmed by reading. This follows the intentional furthest-episode watched model, but clashes with a separate Rewatching list status.
- **Fix direction (M):** Track the active rewatch position separately from historical completion and use it for the rewatch hero action.

## Lists and following

### T8 — Watching can be saved while establishing the follow fails (painful)

> **Correction on review:** lowered from broken. It needs the lookup to fail, and choosing Watching again or playing an episode repairs it.

- **Steps:** Add a never-watched series to Watching while offline, with no cached latest-episode lookup. Reopen its list menu after the connection comes back.
- **Happens:** Watching is persisted before the network lookup that creates the follow record. A failed lookup raises a generic Unexpected error toast; the button still says Watching and both new-episode switches are absent. Reconnection does not independently establish the follow. Selecting Watching again is a workaround once the network returns, but there is no indication that this is needed.
- **Expected:** A Watching entry should have a usable follow configuration, including an explicit retry or pending baseline if catalog lookup fails.
- **Cause:** `lib/lists/notifier.dart:87` `WatchListsNotifier.set` awaits `_set` before `follow`; `lib/following/notifier.dart:115` `follow` awaits `latestEpisode` before committing the record. `lib/ui/components/list_button.dart:72` `_episodeActions` returns no controls when `followed == null`. The normal automatic checks use `lib/following/tracked.dart:10` `trackedSeriesProvider`, which intersects existing follow records with lists and cannot create the missing follow. `lib/shared/net/reconnect.dart:25` only tracks provider evaluation failures, not this imperative call.
- **Confidence:** Confirmed by reading.
- **Fix direction (M):** Track follow initialization separately from list persistence, expose retry/pending, and retry failed baselines on reconnect.

### T9 — A rewatched show can download and notify automatically but its switches disappear (painful)

- **Steps:** Complete a series, start replaying it until the list changes to Rewatching, then open its title menu to disable notifications or automatic downloads.
- **Happens:** Both switches disappear even though Rewatching is still tracked by the automatic services. To turn them off, move the show to Watching temporarily or use global settings.
- **Expected:** Every per-title setting that is active in Rewatching should remain controllable there.
- **Cause:** `lib/ui/components/list_button.dart:44` `ListButton.build` only inserts `_episodeActions` for `WatchStatus.watching`. `lib/following/tracked.dart:16` includes watching and rewatching; `lib/following/auto_downloads.dart:99` checks those tracked shows.
- **Confidence:** Confirmed by reading.
- **Fix direction (S):** Expose the same switches for both tracked statuses.

### T10 — The notification switch can be checked while the global setting prevents delivery (annoying)

- **Steps:** Turn off new-episode notifications globally, then open the list menu of a followed show with its per-series notification preference enabled.
- **Happens:** Notify about new episodes remains checked and can be toggled even though the app will not deliver them. Automatic download has a separate global gate in this same menu, so the two settings convey different effective states.
- **Expected:** Explain that notifications are disabled globally and still allow the per-series preference to be managed with its effective state clear.
- **Cause:** `lib/ui/components/list_button.dart:81` `_episodeActions` checks `followed.notify` alone; `lib/following/release_alerts.dart:106` requires `settings.notifyNewEpisodes` as well. `lib/settings/notification_settings.dart:21` combines the global enabled/newEpisodes switches.
- **Confidence:** Confirmed by reading.
- **Fix direction (S):** Display the global override alongside the per-series setting, with a path to change it.

### T25 — A slow automatic completion can overwrite a newer explicit list change (annoying)

> **Correction on review:** lowered from painful. The missing recheck is real, but needs a list change during one slow lookup.

- **Steps:** Finish the latest episode of a series whose ending metadata requires a slow lookup. Dock playback while that lookup is pending and change the title's list status to Paused or Dropped, or remove it from lists.
- **Happens:** When the old lookup resolves as a completed series, the title is put on Completed even though the viewer chose another status in the meantime. A similarly timed paired list update can be overwritten. The newly written entry receives a fresh revision, so the change can propagate to other devices.
- **Expected:** Preserve the latest explicit list intent when older playback-driven work completes.
- **Cause:** `lib/lists/notifier.dart:156` `WatchListsNotifier.record` captures status before awaiting `_finishes`, then calls `_set` at line 162 without rechecking the latest status or intent. `_set` at line 101 creates a new revision. Explicit `set` guards its own asynchronous Completed lookup at lines 63–86; the automatic path bypasses that guard. `lib/player/engine_tracking.dart:106` calls the record method as a progress save. `test/following/intent_regressions_test.dart:188` covers the explicit Completed-vs-Dropped race, a different path.
- **Confidence:** Confirmed by reading the captured state and post-await write. Timing requires a slow un-cached completion lookup.
- **Fix direction (M):** Capture and validate the applicable list revision/intent after awaits in automatic status transitions.

### T29 — The new-episode switches have different sync scopes without saying so (annoying)

- **Steps:** Disable Download new episodes on a paired phone expecting to stop a show's automatic downloads, then open the same title on desktop. Compare the Notify about new episodes switch. Change the global download mode after toggling a title once.
- **Happens:** The notification choice travels between devices, but automatic download is a local override and can stay enabled elsewhere. Neither switch's text explains the scope. A download override that happens to match the global default still remains explicit and cannot be returned to inheriting the global setting via this menu.
- **Expected:** Identify the effective scope and distinguish using the device default from an explicit override.
- **Cause:** `lib/ui/components/list_button.dart:81` `_episodeActions` labels both switches identically in scope and at line 91 always sets an explicit Boolean. `lib/following/notifier.dart:204` supports null to restore the default; `lib/settings/following_settings.dart:30` interprets null based on global mode. `lib/following/snapshot.dart:27` and line 74 deliberately preserve device-local autoDownload, while `docs/sync/ARCHITECTURE.md:57` explicitly documents this split. `test/following/snapshot_test.dart:51` exercises it.
- **Confidence:** Confirmed by reading. Device-local downloads are deliberate.
- **Fix direction (S):** Label the download switch as applying to this device and expose Use device default when an override exists.

## Seasons and episode controls

### T11 — The page says an episode aired before its season actions consider it aired (painful)

- **Steps:** Open an episode on its listed release date before the end of that day in US Pacific standard time. Try marking or downloading its season, or check Continue after the preceding episode.
- **Happens:** The row is playable/downloadable and the header can expose bulk actions. The marker and season download omit the episode; a season whose only episode is dated today may do nothing when marked. Continue can say Caught up during the same period. This occurs across time zones, especially well ahead of US time.
- **Expected:** Consistent availability and an understandable explanation when an episode is not eligible for a bulk action yet.
- **Cause:** `lib/ui/pages/title/episode_list.dart:129` and `title_episodes.dart:73` use local midnight via `ImdbDate.dateTime`; `lib/lists/mark_watched.dart:50`, `lib/library/season_download.dart:180`, and `lib/following/due_episodes.dart:40` use `airDate`, which `lib/following/latest_episode.dart:49` defines as the next day at 08:00 UTC. The latter policy is intentional and covered by `test/following/releases_test.dart:147`.
- **Confidence:** Confirmed by reading.
- **Fix direction (M):** Decide on the shared eligibility rule, including whether to allow manual early play, and present that distinction explicitly.

### T12 — A season with only undated or unnumbered episodes has no bulk controls (annoying)

> **Correction on review:** lowered from painful. It needs unusual catalogue data, and single episodes still work.

- **Steps:** Open an older series or special season with a populated IMDb list whose entries have no complete release dates, or a season containing only an episode numbered zero.
- **Happens:** Dated eligibility is not checked for individual download controls when no future date is known (unnumbered rows have the separate T13 failure). The header reserves an empty box where both season actions normally appear, and the viewer has to act on rows one at a time. For unnumbered episodes the watching-state system cannot identify them either (T13).
- **Expected:** Make availability uncertainty explicit and allow appropriate season operations on confirmed historical episodes, or explain which conditions prevent them.
- **Cause:** `lib/ui/pages/title/title_episodes.dart:73` `_TitleEpisodesState.build` requires `lastAired > 0`, derived from complete local dates and positive episode numbers. `lib/ui/pages/title/episode_list.dart:130` allows individual play/download for unknown dates. `lib/library/season_download.dart:185` only infers dates based on a later dated episode, so simply exposing the existing button for an entirely undated season would still omit entries.
- **Confidence:** Confirmed by reading.
- **Fix direction (M):** Derive group availability from explicit catalog evidence and use an opt-in confirmation for unknown availability when appropriate.

### T13 — Rows without an episode number offer playback that cannot launch (annoying)

> **Correction on review:** lowered from painful. It only affects episodes IMDb lists without a number.

- **Steps:** Open a season containing an IMDb episode with no numeric episode number. Press its enabled play row or Download action.
- **Happens:** The normal Play launch fails before looking up the media, because it cannot construct a torrent query. The row offers no explanation in advance or alternative for selecting by episode name/ID. Even where an unnumbered item is played through an explicit local source, the row cannot acquire a Watched label. This is niche catalog data.
- **Expected:** Explain missing numbering at the row and offer any safe supported playback path; track completed items by ID even without a number.
- **Cause:** `lib/ui/pages/title/episode_list.dart:130` enables play based on date alone; `lib/player/launch.dart:195` calls `torrentQueryFor`, which throws a FormatException at `lib/player/torrent_lookup.dart:26` when the number is missing (before the local/peer lookup). `episode_list.dart:155` only consults `episodeSeenProvider` for numbered entries; `lib/following/models.dart:184` `numberOf` returns null and `lib/following/notifier.dart:62` `record` ignores such items. `lib/player/models.dart:13` nevertheless preserves the IMDb ID and nullable episode number.
- **Confidence:** Confirmed by reading.
- **Fix direction (M):** Validate numbering before offering torrent search, support verified media by episode ID where possible, and keep per-item completion separately from sequential numbering.

### T14 — Specials become the default visible season while Play starts season one (annoying)

- **Steps:** Open an unwatched series with season 0 specials and season 1 (including a limited series if IMDb supplies those seasons). Press Play after looking at the initially selected season.
- **Happens:** The list defaults to Season 0, even though Play starts the first positive season. The label gives no indication of the discrepancy.
- **Expected:** Default to the same regular season as Play, preserve explicit links to specials, and label season zero clearly.
- **Cause:** `lib/ui/pages/title/title_page.dart:97` retains zero and sorts ascending; `lib/ui/pages/title/title_episodes.dart:41` `_initial` takes the first. `lib/player/queue_builder.dart:86` `QueueBuilder.resolve` explicitly prefers the first positive season.
- **Confidence:** Confirmed by reading.
- **Fix direction (S):** Use the same default-season policy at both entry points.

### T15 — A deep link to a missing episode has no destination error (annoying)

- **Steps:** Follow an episode link from the player or downloads after IMDb moves/removes the episode or its metadata is stale. Also try an episode whose season is no longer listed.
- **Happens:** The page silently falls back to its first season when the route season is unavailable, then pages through that season looking for the requested ID. If all pages are exhausted without finding it, there is no message or alternative destination. It can consume many network requests on a long season.
- **Expected:** Identify the requested episode, indicate that it could not be located, and allow retry or choosing its actual season.
- **Cause:** `lib/ui/pages/title/title_episodes.dart:41` `_initial` falls back to first season. Lines 61–71 auto-page only until found/exhausted/failed, without an exhausted-not-found state. `lib/ui/pages/title/episode_list.dart:73` highlights only a matching row; `lib/imdb/repository.dart:138` has an episode lookup that is not used to recover here.
- **Confidence:** Confirmed by reading. `test/ui/title_page_test.dart:219` and line 259 cover successful links, including beyond the first page.
- **Fix direction (M):** Resolve or verify the destination's season when the supplied route cannot be honored, then show an actionable missing-episode message.

### T16 — The episode rows do not show partial viewing progress (annoying)

- **Steps:** Watch part of an episode, dock or stop playback, and browse a season. Repeat after a synced device supplies a partial timestamp on an episode earlier than the furthest one.
- **Happens:** Rows only show Watched or no watch label. A partially viewed episode is visually indistinguishable from an untouched one, and a user looking for the episode they sampled must remember it or select the hero pickup. In contrast, the hero's Resume can identify only one episode.
- **Expected:** Show partial progress at the episode itself, including saved progress when revisiting older episodes.
- **Cause:** `lib/ui/pages/title/episode_list.dart:138` supplies metadata for dates, rating, peer availability and `episodeSeenProvider`; it never reads watch history for partial progress. `lib/watching/notifier.dart:83` `resumePoint` maintains that per-item state.
- **Confidence:** Confirmed by reading.
- **Fix direction (M):** Expose the same saved progress used for playback in the relevant episode row, including a distinct in-progress state.

### T24 — Watched and paired-device facts disappear behind earlier facts on a phone (annoying)

- **Steps:** Open a populated season on a narrow phone, with a dated, rated watched episode or a downloaded copy on a named paired device. Compare the row to the same row on a wider window.
- **Happens:** The date and rating occupy the beginning of a single metadata line, so the later Watched and peer status may be truncated entirely. The artwork and download action take fixed widths, leaving only a small text column. On the hero, the certificate and later length/count facts can likewise disappear, even though these are available for display.
- **Expected:** Preserve important viewing and availability state and allow the facts to wrap or be read in full on constrained screens.
- **Cause:** `lib/ui/pages/title/episode_list.dart:142` puts date and rating before `elsewhereFact` and Watched; `lib/ui/components/cards/episode_row.dart:93` reserves 128 pixels for compact artwork and line 180 reserves the trailing action. `lib/ui/components/cards/card_parts.dart:74` `MetaLine.build` always uses one line, ellipsis and `softWrap: false`; `lib/ui/pages/title/title_hero.dart:176` similarly puts certificate last in its facts.
- **Confidence:** Confirmed by reading for truncation behavior; exact visible facts vary with width and text scale.
- **Fix direction (S):** Give primary state its own wrapping or reserved row and expose the full metadata of the hero and episode.

## Downloading and offline use

### T17 — A downloaded movie loses its download controls when title details cannot load (annoying)

> **Correction on review:** lowered from painful. It needs to be offline with no cached details, and Downloads still manages the file.

- **Steps:** Keep a movie downloaded, open its title from Downloads or a list when offline after its detailed IMDb cache has been evicted. Try to verify or manage the downloaded file from the title.
- **Happens:** The Downloaded button disappears altogether, despite the supplied title summary being enough to identify the library item. Play remains and can use the local file. The user must return to Downloads to manage it. A series with missing details similarly loses episode rows altogether, even when the library contains them.
- **Expected:** Use the local title and library metadata for local actions independent of catalog detail availability, and expose known downloaded episodes offline.
- **Cause:** `lib/ui/pages/title/title_page.dart:152` requires `d != null` to construct a movie DownloadButton; lines 97 and 125 only construct episode sections from returned seasons. `lib/ui/components/download_button.dart:48` `DownloadButton.build` reads offline state by item ID, and `lib/library/playback.dart:96` already assembles downloaded queues from library metadata.
- **Confidence:** Confirmed by reading.
- **Fix direction (M):** Render offline controls from the known summary and display a clearly labeled local episode fallback when catalog data is unavailable.

### T18 — Season completion ignores undated episodes that the season download includes (annoying)

> **Correction on review:** lowered from painful. It needs an undated episode to be deleted or missing from an otherwise complete season.

- **Steps:** Download a season with a dated E3 and undated E2, then delete E2 alone. Ensure the rest of the listing is loaded and the dated episodes remain downloaded.
- **Happens:** The season can show Downloaded despite E2 being absent. There is no Download the rest action in its completed state. The user has to notice the individual E2 row.
- **Expected:** Completion and Download the rest should use the same episode set the original season download promised.
- **Cause:** `lib/ui/pages/title/season_download_button.dart:41` `_completeProvider` checks only rows with a complete local date (and guards remaining pages). `lib/library/season_download.dart:201` `airedEpisodes` also includes undated numbered rows earlier than the last aired episode. This concerns the composition of the eligible set, independently of the already-known loaded-page issue. The completed-group menu comes from the concurrently edited `lib/ui/components/group_download_button.dart:119`; verify its presentation once that work settles.
- **Confidence:** Confirmed by reading the eligibility mismatch; current group menu behavior depends on the concurrent group download changes.
- **Fix direction (M):** Share the same aired-episode selection for download and completion; retain an explicit unknown state for incomplete catalog pages.

### T27 — A known upcoming movie still offers Play and Download (annoying)

- **Steps:** Open a catalogued film whose future release date is known. Press Play or Download on its title page.
- **Happens:** The hero presents both ordinary actions with no upcoming status or specific release date, so a normal action starts torrent searching even though the movie has not reached its listed release date. The same page correctly disables individually listed future episodes. This does not depend on collection work; search or another ordinary title entry is sufficient.
- **Expected:** Show the upcoming date and clarify whether a manual early search is possible or disabled, leaving Add to list available.
- **Cause:** `lib/imdb/queries/details.dart:15` fetches releaseDate, retained in `lib/imdb/models/details.dart:59`. `lib/ui/pages/title/title_page.dart:143` always wires Play, and line 152 supplies Download for non-series with details, without consulting releaseDate. `lib/ui/pages/title/title_hero.dart:187` shows only the year; `lib/ui/pages/title/episode_list.dart:130` has a future-date gate for episode rows.
- **Confidence:** Confirmed by reading.
- **Fix direction (S):** Surface known availability in the hero and distinguish a deliberate early search from normal playback/download.

## Reading title information, cast and reviews

### T19 — Long movie titles and plots can never be read in full on the title page (annoying)

- **Steps:** Open a movie with a long title or longer synopsis, especially on a narrow or short viewport. Try to expand the clipped title or read the rest of the plot.
- **Happens:** The title is limited to two or three lines, and the plot to two or five. There is no expansion, selectable full text, or external details link. Short windows also remove genres and principal credits entirely. The comment says credits wait for sections below, but the only credits section is filtered down to Cast.
- **Expected:** Let the reader expand available text and access key facts even in a short window.
- **Cause:** `lib/ui/pages/title/title_hero.dart:216` `_Copy._parts` clamps the title; line 259 clamps plot, lines 250 and 271 omit genres and credits in short layout. `lib/ui/pages/title/title_page.dart:118` only passes Cast to the other credit sections. `lib/imdb/models/details.dart:61` already retains credits and videos; the hero has no IMDb link or trailer action. No requirement to implement trailer playback is inferred.
- **Confidence:** Confirmed by reading.
- **Fix direction (S):** Add a readable expansion for clipped metadata and an accessible details/credits entry point on constrained layouts.

### T20 — Show all cast is limited to the first twenty credits, including non-cast credits (duplicate)

> **Correction on review:** the same issue as N1 and N2 in person.md. Fix them once.

- **Steps:** Find a movie or show with many credits. Scroll through the Cast shelf or, on a wide series page, press Show all. Try to find a supporting actor outside the initial response or open a director from the hero.
- **Happens:** The page treats the first 20 credits as the complete cast, potentially presenting far fewer than 20 actors after filtering. Show all only expands that subset. Principal credit names are plain truncated text and there is no other crew section. There is no path to more credits from the page even though the catalog supplies pagination.
- **Expected:** Indicate when credits are partial, allow the viewer to fetch more, and make named principal people navigable.
- **Cause:** `lib/imdb/providers.dart:22` `titleDetailsProvider` requests `previewLimit: 20`; `lib/imdb/queries/details.dart:16` fetches paged credits, then `lib/ui/pages/title/title_page.dart:118` filters the returned items to Cast. `lib/ui/pages/title/cast_column.dart:35` expands only the supplied array and line 42 reports its length; `title_shelves.dart:65` likewise reports loaded cast count. `title_hero.dart:334` converts principal credits to plain names and `_Credit` at line 348 renders Text.rich. `lib/imdb/repository.dart:205` exposes paged credits but this page never invokes it. Recommendations also stop at the preview of 20 (`title_shelves.dart:110`), although that shelf makes no claim to be exhaustive.
- **Confidence:** Confirmed by reading.
- **Fix direction (M):** Page credits with an honest loaded/total count, and link principal credits by person ID. Offer further recommendations when there is a useful catalog continuation.

### T21 — Failed reviews and reviews consisting only of spoilers look like no reviews (annoying)

- **Steps:** Open a title where the review request fails, or a title whose first spoiler-filtered page is empty despite spoiler reviews existing. Look for the Reviews section and try to retry or enable spoilers. Alternatively enable spoilers before a failure.
- **Happens:** With spoilers off, the whole shelf and its Show spoilers switch disappear once loading settles. With spoilers on, an empty fixed-height shelf with the switch remains, even for an error. There is no retry or explanation; reviews are fetched only in batches of 12 and the provider discards the next cursor. A permanently failed non-auto-disposed review provider can survive revisits (network failures that reach `ReconnectReloader` can recover automatically).
- **Expected:** Distinguish unavailable reviews, zero reviews and spoiler-filtered results; allow retry and access to further reviews.
- **Cause:** `lib/ui/pages/title/title_shelves.dart:137` filters empty content then line 144 returns `SizedBox.shrink()` on empty non-loading non-spoiler state, independent of `hasError`; line 163 builds zero items with spoilers on. `lib/imdb/providers.dart:33` `titleReviewsProvider` requests 12, returns `page.items`, and retains provider state. `lib/imdb/repository.dart:185` supports pagination and spoiler filters.
- **Confidence:** Confirmed by reading. Existing `test/ui/reviews_loading_test.dart` checks the loading placeholder, not these failure/filtered-empty distinctions.
- **Fix direction (M):** Keep a small section header with state-specific feedback, a retry and spoiler control when relevant, and allow pagination.

### T22 — Enabling spoilers for one title exposes review excerpts on other titles (annoying)

> **Correction on review:** lowered from painful. The switch is opt-in, documented as lasting for the session, and off by default.

- **Steps:** Enable Show spoilers for a movie already watched, open a recommendation or another series you have not seen, and scroll to its reviews.
- **Happens:** Spoiler review excerpts are immediately visible for the unrelated title. The badge identifies a spoiler but its text is already displayed, potentially revealing a plot point before the viewer notices the toggle.
- **Expected:** Make spoiler consent title-specific, or conceal each spoiler until the reader reveals it with an explicit global preference.
- **Cause:** `lib/titles/reviews.dart:3` `showSpoilersProvider` is explicitly session-wide; `lib/ui/pages/title/title_shelves.dart:133` every shelf uses that global value. `lib/ui/components/cards/review_card.dart:98` renders a badge while line 114 renders the excerpt itself.
- **Confidence:** Confirmed by reading. This is documented deliberate behavior in the provider.
- **Fix direction (S):** Scope spoiler consent by title, with an explicit option if the user wants spoilers everywhere.

## Input, compact playback and constrained layouts

### T23 — A docked player covers the last review tiles and their controls (polish)

- **Steps:** Dock video in the lower-right corner, open a title and scroll to the very bottom, especially on a short window. Try to tap a review underneath the video. Move the player away if possible.
- **Happens:** The floating video sits in front of content, and the last shelf only has ordinary bottom gutter padding. At maximum vertical scroll, content behind the video cannot be moved farther up using the page scroll. Dragging the mini player elsewhere or closing it provides a workaround on pointer/touch; TV interaction needs a run to verify the exact reachability.
- **Expected:** Content and focus targets remain reachable while the player is docked, including the end of the page.
- **Cause:** `lib/ui/pages/player/player_host.dart:30` overlays player on the full shell Stack; `_PlayerFrame.build` at line 115 places it in a corner with pointer input. `lib/ui/pages/title/title_page.dart:215` adds only `gutter * 2` bottom padding, independent of player presence/geometry.
- **Confidence:** Confirmed by reading for overlap geometry; needs running-app verification of narrow, short and TV interaction.
- **Fix direction (M):** Reserve scroll clearance for the docked player or allow a predictable way to move it away from focus targets.

## Needs checking in the running app

- TV D-pad navigation from hero to cast/recommendation/review shelves, then across lazily built horizontal tiles and down to episode download buttons. `Shelf` uses zero horizontal cache extent and hover-only paging arrows, while `Interactive` requests `ensureVisible` for remote focus. Verify whether traversal can actually reach a tile beyond the viewport and whether focus moves to unrelated content. Inspecting Flutter source confirmed lazy creation, but does not establish the outcome for this app's focus policy.
- A long review in a short viewport or at large text scale. `review_dialog.dart:39` keeps headline, metadata and Close outside the Flexible scroll area. Try an exceptionally long review/headline and remote Page Down/arrow scrolling with Close focused. Verify whether content can be reached and whether headline leaves enough height for the body.
- T1 at ordinary and very short viewport sizes with taller hero/cast; T4 after scrolling sections fully out of cache; T23 with mini player in each corner. Check focus as well as visible overlap.
- Seasons on very wide windows near the transition to side cast, and at widths where season controls are labelled by full window size but the episode column is narrow. Test long group labels, device names, E1000 codes, large text scaling and 320px phones. Existing layout tests cover ordinary screen sizes, not all those combinations.
- Press Continue during a slow unresolved pickup, press twice, then navigate to another title or Back. `PickUpButton` keeps its callback active while pending; `playOrPickUp` captures launch/route notifiers before awaiting and does not cancel on page departure. Check whether provider disposal actually cancels that lookup or whether a delayed launch interrupts the new page. Do not assume the latter without observing the provider lifecycle.
- Open a season with very many episodes, repeatedly Show more, then resize across the two-column threshold. The entire loaded season builds as one Column of Rows in `episode_list.dart:71`, not a virtualized episode list; quantify actual latency and focus-position changes before classifying a performance problem.
- Verify a same-item launch in T7 against actual native playback, including paused local media, a peer stream and a torrent still buffering. The new session creation is confirmed, the degree of interruption needs playback observation.
- Collection shelf empty, failed, upcoming titles and collection download review after the concurrent collection/group changes finish. Current title page only displays non-null collection data and marks the current movie non-navigable; no collection-specific fault is asserted against work in progress.

## Checked and fine

- Home, search and list title opens share `openTitle`; person filmography and recommendations use the same title route. The supplied summary is shown while details are fetched. `TitleLink` and player item preview preserve explicit episode destinations and dock playback. Existing tests cover route links, normal Back/system Escape, and deep links extending past page one. Notification destination is the exception in T2.
- Details have an online Retry, and offline errors are intentionally replaced by the available summary. The bootstrap reconnect observer invalidates failed providers when connectivity returns. Episode fetches keep earlier pages on a load-more failure and retry the same cursor; duplicate load-more requests are guarded. T3 concerns retained stale successful responses and the notifier's caught failure state.
- `PickUpButton` reserves its width and shows a skeleton for pending metadata, then Retry continue for failures. Local history supplies Resume synchronously, and saved next-episode metadata is reused on reopening. Tests in `test/titles/pick_up_test.dart` cover ordinary resume, next episode, caught up and saved next metadata. Existing failure swallowing was excluded as requested.
- Explicit list removal confirms the action and suppresses pickup intent while retaining viewing history; `test/lists/removed_viewing_test.dart` tests removal and restoration across reopening. Latest Completed intent is guarded against a later Dropped intent (`test/following/intent_regressions_test.dart:188`).
- Normal season switches use a separate provider key, retaining pages already loaded. Season marker fetches all pages before marking, rather than stopping at first display page (`test/following/intent_regressions_test.dart:229`). Ordinary unmark of one season leaves the others intact and asks for confirmation. The known partially loaded button-state issue is excluded.
- Future-dated rows normally have no Play or Download callback; direct episode playback can start with known item metadata before the full queue resolves, and failed series queue resolution has an offline downloaded-queue fallback. Movie and episode downloads share local/cache/peer lookup, review/error reporting and confirmed cancellation paths. Download actions and player issues already audited in the other reports are excluded.
- Paired device facts appear in episode metadata and movie download controls, with explicit play-from-device, copy-here and torrent alternatives. The local-state and peer-state choice in `DownloadButton` is consistent for both types of title.
- Cast person rows have independent navigation, recommendation cards open the related title, and the current collection movie is deliberately labelled This movie. Existing collection download changes were not evaluated as unfinished work.
- Reviews use full fetched text in a scrollable adaptive dialog, show rating and byline, and have an explicit Close. Spoiler filtering is off by default, reflected in the repository query and existing title-page test. T21 and T22 cover failure and consent scope.
- Hero actions wrap on wider layouts, compact actions share width, short layouts omit large poster, wider content is width-capped and cast can sit beside episodes. Existing title and responsive layout tests exercise representative desktop/phone/tablet dimensions. No layout pass was rerun.

## Deliberate behaviour worth reconsidering

- Season markers and follow polling count dated episodes as aired only after the Pacific release day finishes. The test codifies this conservative timing; T11 shows the manual controls disagree with it.
- A manual follow establishes the latest aired episode as a notification baseline without treating it as watched, so Play starts at the beginning. That is useful for notification subscribers but needs a clear Watching setup state when lookup fails (T8).
- Explicit list removal preserves old history but hides pickup prompts, as documented and tested. T26 covers the discrepancy between the resulting Play label and the saved start point.
- Notification preferences sync while automatic-download preferences deliberately remain device-local. T29 concerns the menu communicating this distinction and the inherited default.
- The hero intentionally hides genres/credits when height is scarce, and reads short text excerpts. T19 documents the missing route to the full facts, even though compact presentation itself is reasonable.
- Reviews intentionally disappear when they cannot be reached and spoilers are session-wide (T21, T22). Those decisions make normal reading and spoiler consent less predictable across titles.
- The catalog intentionally exposes preview pages of credits, recommendations and videos, and does not persist signed video URLs. T20 concerns misleading completeness and access to the available people, not a demand to integrate another video service.
