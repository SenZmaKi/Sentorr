# Player usability audit

## Summary

38 findings: **4 broken, 23 painful, 9 annoying, 2 polish.** Static audit of the working tree. Existing tests and documented behavior were considered; no app, browser or native playback run was performed. The working tree changed during the audit, so paths are paired with symbols; findings that rely on concurrent collection and group-download changes are excluded.

Five most worth fixing:

1. **P1** Long seasons silently skip episodes at the queue limit.
2. **P38** Restoring after a quit can reopen the old torrent instead of the finished download.
3. **P3** The TV mini player cannot receive remote focus.
4. **P4** A failed torrent search in the player offers no retry or editable search.
5. **P27** Choosing a paired copy during launch disables ordinary reconnect and fallback.

## From Play to the first frame

### P5 — Play can use a torrent excluded by the visible filters (painful)

**Steps:** Open the launch review, show all torrents, select a release and apply a filter that excludes that release. Press Play, including when the list says no torrents match.

**Happens:** The primary button still uses the hidden selection. The empty-filter message offers Clear filters, but Play remains enabled. The same issue exists in the in-player picker.

**Expected:** The action identifies which release will actually play, or requires a visible selection.

**Cause:** `lib/ui/pages/torrent_picker/torrent_picker.dart:51` (`_TorrentPickerState.build`) filters only the displayed list; `lib/ui/pages/launch/launch_dialog.dart:113,313` (`_play`, `_primary`) and `lib/ui/pages/player/torrents_panel.dart:116,143` (`build`) retain and submit the parent selection. Changing the sort alone is harmless because selection is by candidate identity.

**Confidence:** Confirmed by reading.

**Fix direction (S):** Clear an excluded selection or retain an explicit, visible selected-release summary above the action.

### P6 — Pause during loading does not hold the impending playback (painful)

**Steps:** Start a slow torrent, then press K/Space or Play/Pause while the cover says it is connecting or preparing. Try again before the first frame.

**Happens:** The control operates directly on the native player's current state, which does not yet represent the incoming file. Opening the file later uses the session's autoplay decision. There is no persistent viewer pause intent for an ordinary loading stream.

**Expected:** A viewer who pauses a pending start can leave it prepared without unexpected playback.

**Cause:** `lib/ui/pages/player/bottom_bar.dart:132` (`_row`) always enables the transport; `lib/ui/pages/player/player_actions.dart:45` (`togglePlay`) calls `playOrPause`; `lib/ui/pages/player/player_page.dart:75` (`_canAutoplay`) checks timer, recovery and focus only; `lib/player/stream/torrent_playback_loading.dart:34,253` (`_playLocal`, `_openStream`) passes a separate autoplay decision when opening. Recovery and sleep timer explicitly support deferred autoplay, ordinary transport does not.

**Confidence:** Confirmed by reading for the missing intent; check the native transport's interim state during an actual slow open.

**Fix direction (M):** Maintain desired playback state independently of the native transport and apply it on readiness; show the pending state on the button.

### P7 — Keyboard actions can bypass the launch countdown interruption (painful)

**Steps:** During an exact-match or paired-device countdown, navigate with Tab or the TV remote, then activate a focused control.

**Happens:** The enclosing Focus only receives unhandled key events. A descendant consuming navigation or activation can prevent `_interrupt` from being called, although the dialog promises any key stops the countdown. Pointer down does interrupt it.

**Expected:** Interaction with the dialog reliably gives the viewer time to make a choice.

**Cause:** `lib/ui/pages/launch/launch_dialog.dart:104,138–147` (`_interrupt`, `build`). Flutter focus events propagate from the primary focus toward ancestors until handled; Listener handles pointer input separately.

**Confidence:** Needs a run in the app to check Tab, D-pad traversal and Select on the launch dialog under a short countdown.

**Fix direction (S):** Observe key activity before descendants consume navigation and activation while this dialog counts down.

### P36 — Automatic torrent switching ignores the configured countdown length (annoying)

**Steps:** Set Countdown length to 15 or 30 seconds for enough time to read torrent prompts. Play a torrent that fails and has alternatives.

**Happens:** The automatic-switch prompt waits four seconds regardless of the chosen duration. The initial exact match and paired-copy review honor the setting.

**Expected:** A setting described as the wait for prompts that count down also applies to automatic replacement prompts, or their separate behavior is explained and configurable.

**Cause:** `lib/ui/pages/settings/sections/choosing_section.dart:189–204` (Countdown length); `lib/player/stream/torrent_playback.dart:98–100` (`switchDelay`) hardcodes four seconds and says it matches the exact-match wait; `lib/player/stream/torrent_playback_failures.dart:107–113` (`_fail`) uses it; `lib/ui/pages/player/switching_prompt.dart:32–35,49–54` (`_countdown`, `_start`) uses the same constant. The launch dialog takes the actual preference (`lib/ui/pages/launch/launch_dialog.dart:51–56`).

**Confidence:** Confirmed by reading.

**Fix direction (S):** Supply the configured delay to recovery and render the prompt using the actual retry deadline.

### P38 — Automatic restore tries the old torrent even when a finished download exists (broken)

**Steps:** Stream a movie, download it while watching, finish the download without closing the player, then quit or crash mid-movie. Restart while offline.

**Happens:** Recovery has the streaming release in its checkpoint. Startup sees that the item has an offline copy and immediately restores it, but supplies the remembered torrent explicitly. The torrent path bypasses normal local and peer discovery, potentially waiting for metadata or peers even though the complete local file exists. If the parked/retained stream is usable it may still play, but that does not ensure the current downloaded file is chosen. Starting via normal Play uses local discovery first.

**Expected:** Recovery checks the current offline copy before attempting to reopen the remembered release; playback begins paused at the recovered position.

**Cause:** `lib/player/engine_tracking.dart:37–53` (`checkpoint`) saves the release; `lib/app/bootstrap.dart:349–365,501–535` (startup and `_restorePlayback`) restores available offline items with an explicit candidate; `lib/player/stream/torrent_playback_sources.dart:32–62` (`_playFrom`) bypasses discovery when a torrent is supplied. `lib/home/downloaded.dart:24–30` (`playableOfflineProvider`) indicates local or peer completion but doesn't pass the source itself. `lib/player/launch.dart:250–277` (`_run`) normally resolves usable offline sources before remembered release selection.

**Confidence:** Confirmed by reading for routing; check offline restart after saving a stream, with the old stream cache evicted and the download intact, to reproduce the failure without cache masking it.

**Fix direction (M):** Use the normal media-source discovery while retaining the checkpoint start and paused intent, resorting to the saved release only if no local/peer source is usable.

## Torrent failure and switching

### P4 — A failed torrent search in the player offers no retry (painful)

> **Correction on review:** lowered from broken. Closing and reopening the panel does search again; only the custom title is lost.

**Steps:** Open Torrents while playing a remembered release or enter a different title to search. Lose connectivity until the search throws, then reconnect.

**Happens:** The list and search field are replaced with `LaunchFailure`. The footer only offers Cancel and Stream this torrent. There is no retry or editable query in this state; closing and reopening the panel is required, losing the custom search.

**Expected:** Retry the search in place or edit its query, retaining the currently playing source.

**Cause:** `lib/ui/pages/player/torrents_panel.dart:89–99,137–149,159–181` (`_search`, `build`, `_body`). `LaunchMiss` includes a search control but the exception branch does not. The launch dialog has an explicit Try again action (`lib/ui/pages/launch/launch_dialog.dart:286`).

**Confidence:** Confirmed by reading.

**Fix direction (S):** Keep the search controls available on failure and provide a retry using the last submitted query.

### P8 — The old torrent selection remains actionable while a new search runs or fails (painful)

**Steps:** Select a replacement torrent, submit a new search, and press Stream this torrent while the spinner is visible or after an exception.

**Happens:** The old selection is cleared only on successful search completion. The footer can switch to the previous selection while the visible results have disappeared.

**Expected:** The pending or failed search state should prevent accidentally committing a stale choice.

**Cause:** `lib/ui/pages/player/torrents_panel.dart:69–99,112–149` (`_search`, `build`). `_selected` survives search start and catch; the button checks selection and current hash only.

**Confidence:** Confirmed by reading.

**Fix direction (S):** Disable submission during search; clear or explicitly retain a labelled previous choice on failure.

### P9 — Switching torrents while paused resumes playback (painful)

**Steps:** Pause an episode, open Torrents and choose another encode.

**Happens:** The old position is preserved, but the replacement opens using `canAutoplay`, which normally returns true. Automatic recovery can likewise resume an ordinary paused torrent.

**Expected:** Preserve both position and play/pause intent across a source change.

**Cause:** `lib/player/stream/torrent_playback_sources.dart:177–221` (`_switch`, `_switchByViewer`) captures position only; `lib/player/stream/torrent_playback_loading.dart:253–260` (`_openStream`) invokes `canAutoplay`; `lib/ui/pages/player/player_page.dart:75` (`_canAutoplay`) has no ordinary paused-state condition. Peer recovery already has `_peerDesiredPlaying`.

**Confidence:** Confirmed by reading.

**Fix direction (M):** Capture desired playing state before releasing the old source and carry it into manual and automatic replacements.

### P10 — Failure and automatic-switch prompts disappear in mini player and PiP (painful)

**Steps:** Minimize while a torrent connects, or use PiP when the current stream dies. Wait for all alternatives to fail.

**Happens:** The opening cover is removed on failure and no failure explanation or retry action appears in the mini player. The user must expand it to discover the error. The automatic-switch countdown is also absent even though its timer still runs.

**Expected:** A compact status identifies the failure or pending switch and offers Expand to recover.

**Cause:** `lib/ui/pages/player/player_page.dart:338–365,368–378,413–420,437–485` (`build`, `_failure`); `lib/player/stream/torrent_playback_failures.dart:107–113` (`_fail`) starts the independent timer. MiniChrome receives item and queue status only.

**Confidence:** Confirmed by reading.

**Fix direction (M):** Surface failure and switching state in compact chrome and retain a route to full recovery.

### P11 — A previously successful torrent is marked failed after explicitly trying it again (annoying)

**Steps:** Let a torrent fail, switch to another, then return to the original after peers recover. Open the Torrents panel after it succeeds, and switch away once more.

**Happens:** While it plays, its Playing badge takes precedence. Once another torrent plays, it remains marked Failed even after that successful retry and is excluded from future automatic alternatives.

**Expected:** A successful manual retry clears that release's obsolete failure mark.

**Cause:** `lib/player/stream/torrent_playback_sources.dart:191–199` (`_switch`) retains the failed set unless supplied a new search; `lib/player/stream/torrent_playback_loading.dart:161–163` (`_stream`) updates stage only; `lib/player/stream/torrent_playback_failures.dart:88–92` (`_fail`) excludes the failed set; `lib/ui/pages/torrent_picker/torrent_picker.dart:139–144` (`_mark`).

**Confidence:** Confirmed by reading.

**Fix direction (S):** Clear the successful hash after a replacement begins streaming.

### P27 — Selecting the paired device during launch disables normal peer recovery for the whole episode (broken)

**Steps:** Accept the Play from paired device offer. Once video is playing, disconnect that device briefly or let it sleep, then bring it back.

**Happens:** A source supplied explicitly to the playback session is pinned, disabling the stall watchdog and making native open/read failures skip the normal peer reconnect and torrent fallback path. The launch path never removes this pin after successful playback. The same playback engine reconnects normally when it discovers a peer itself or completes a handoff.

**Expected:** A selected peer is used for the initial open, then the usual bounded reconnect/recovery applies to the accepted playback.

**Cause:** `lib/player/launch.dart:124–135` (`playFromPeer`) passes `source`; `lib/player/stream/torrent_playback.dart:228` (`play`) sets `_pinnedSource` for any explicit source; `lib/player/stream/torrent_playback_peer_recovery.dart:37–51,65–79` (`_watchPeer`, `_recoverPeer`) disables recovery when pinned. `lib/player/continuity_receive.dart:139–145` (`start`) is the only production caller of `allowPeerRecovery`. `docs/sync/continuity.md:85–88` describes the pin for initial handoff acceptance, and `test/player/torrent_playback_test.dart:138` explicitly tests that preparation contract.

**Confidence:** Confirmed by reading. The exact native symptom depends on whether the failure results in a stall or a reported error.

**Fix direction (M):** Separate source selection from handoff preparation pinning; release the pin on accepted normal launches while preserving the two-phase handoff contract.

### P28 — A missing downloaded file silently falls back to a torrent (painful)

**Steps:** Download a movie and then move its file outside Sentorr. Press Play on the title or episode while online or offline.

**Happens:** The finished-file lookup checks existence and logs that it is missing, then returns a peer or torrent fallback. The viewer sees ordinary torrent searching or a generic failure, with no explanation that the downloaded file is gone or how to recover the existing download. A successful fallback can use network data unexpectedly.

**Expected:** Identify the missing local file and offer recovery, locating the file, or streaming instead.

**Cause:** `lib/library/playback.dart:49–88` (`offlineSourceFor`) logs missing files and returns another source; `lib/player/stream/torrent_playback_sources.dart:59–75` (`_playFrom`, `_playSaved`) falls through to `_playSearched` when a file vanishes between lookup and open. The dedicated local recovery UI in `lib/ui/pages/player/player_page.dart:452–474` requires a failed stream with a local-file path.

**Confidence:** Confirmed by reading of the fallback path. A download-library-specific missing-file message before reaching this path may vary by entry point; reproduce using normal Play on the downloaded item.

**Fix direction (M):** Carry a missing-download reason through discovery and offer explicit local recovery before network fallback.

## Transport, seeking, sound and captions

### P12 — A cancelled scrub still seeks (painful)

> **Correction on review:** the outcome stands but the cause is different. Flutter only calls `onHorizontalDragCancel` before a drag is accepted, when `_drag` is still null and `_endDrag` does nothing. A system cancel during an accepted drag arrives as `onHorizontalDragEnd` (`monodrag.dart`, `didStopTrackingLastPointer`), so changing the cancel callback alone will not fix it; watch for `PointerCancelEvent` instead.

**Steps:** Drag the progress thumb, then have the gesture cancelled by the system, e.g. interruption during touch scrubbing.

**Happens:** Cancellation calls the exact same commit function as releasing normally. A seek can land at a position the viewer never confirmed.

**Expected:** On cancellation restore the current playback position and release the scrub lock.

**Cause:** `lib/ui/pages/player/seek_bar.dart:130–137,180–195` (`_endDrag`, `build`). `onHorizontalDragCancel` uses `_endDrag`, which issues `_seek`.

**Confidence:** Confirmed by reading; exercise an Android pointer cancel to verify the concrete interruption path.

**Fix direction (S):** Separate drag cancellation from commit and clear previews and scrub visibility on both paths.

### P13 — Slow seeks make the progress thumb jump back while still buffering (annoying)

**Steps:** Seek far ahead into unbuffered media on a slow torrent. Wait longer than two seconds.

**Happens:** The pending marker is dropped after a fixed two seconds, regardless of the engine's seek/buffering state; the displayed thumb falls back to the old reported position until the seek lands.

**Expected:** Keep the target and a pending indication until the seek succeeds, fails or is replaced.

**Cause:** `lib/ui/pages/player/seek_bar.dart:53–95` (`_played`, `_seek`, `didUpdateWidget`). `lib/player/engine.dart:209–224` (`seek`) tracks seek generation and buffering separately; the seek bar never uses their outcome.

**Confidence:** Confirmed by reading; actual duration of native position updates depends on source.

**Fix direction (M):** Tie the pending position to the active seek generation and explicit completion/failure.

### P14 — Muting and restarting loses the previous volume (annoying)

**Steps:** Set volume to 175%, mute, close and reopen the player or restart the app. Unmute.

**Happens:** The persisted volume is zero; unmute restores the new PlayerUi's default 100%, losing the previous 175% (likewise a quiet 15%).

**Expected:** Muting survives restart with the selected volume intact and restores the same level on unmute.

**Cause:** `lib/ui/pages/player/player_actions.dart:91–102` (`toggleMute`); `lib/ui/pages/player/player_ui.dart:59–60` (`volumeBeforeMute`); `lib/player/engine.dart:273–277` (`setVolume`) saves the zero as the actual volume. Existing playback preferences tests verify 0–200% bounds but do not store a separate mute preference.

**Confidence:** Confirmed by reading.

**Fix direction (S):** Persist mute separately from volume, or persist the last nonzero level alongside mute.

### P15 — A failed audio track selection is silently retained as the preference (painful)

**Steps:** Choose a different audio track on a file where native track selection fails, then reopen the episode.

**Happens:** The preference is saved before the command settles. The failure is logged; the menu can subsequently show the old native selection but gives no reason. Reopening can try the failed preference again.

**Expected:** Explain the failed change and keep the last confirmed selection, with a retry option.

**Cause:** `lib/player/stream/audio_tracks.dart:51–55,92–106` (`choose`, `_select`); `lib/player/engine.dart:77–79` (`saveSelection`); `lib/ui/pages/player/settings_menu.dart:237–248` (`_audio`). `lib/ui/pages/player/track_selection.dart:76–95` (`_resolve`) polls native IDs, which helps avoid a misleading checkmark but does not surface the refusal.

**Confidence:** Confirmed by reading for failure handling.

**Fix direction (M):** Acknowledge selection only once the native track is confirmed and expose a failed/pending state in the menu.

### P16 — Out-of-sync captions and audio cannot be corrected in the player (painful)

**Steps:** Play a release whose subtitles lead the actual dialogue by a second, or whose audio/video sync is consistently wrong. Open the subtitle/audio controls.

**Happens:** The controls are track lists and Off only. There is no timing adjustment, so even an otherwise usable file requires selecting another torrent or accepting the mismatch. This is concrete on torrent releases with timing mismatches.

**Expected:** A simple offset in either direction, resettable per file, as in VLC/mpv.

**Cause:** `lib/ui/pages/player/settings_menu.dart:237–283` (`_audio`, `_subtitles`); `lib/ui/pages/player/player_input.dart:74–145` (`_handle`) contains no delay operation.

**Confidence:** Confirmed by reading of exposed controls; verify native offset options and custom caption rendering before implementing.

**Fix direction (M):** Expose per-file audio and subtitle delay, including an obvious reset and feedback about the current offset.

### P17 — Chapter names disappear precisely where preview frames are unavailable (polish)

**Steps:** Hover the seek bar over an identified intro or credits on a peer stream or undownloaded range.

**Happens:** The time bubble shows only time even when a named segment is known; the label appears only after a preview image arrives. Peer playback intentionally has no preview source, so it never shows those labels.

**Expected:** The segment label works independently of thumbnail availability.

**Cause:** `lib/ui/pages/player/seek_bar.dart:221–239,252–255` (`build`, `_bubbleLabel`); `lib/ui/pages/player/scrubber.dart:35–47` (`_chapters`); `lib/player/stream/torrent_playback.dart:182–192` (`previewSource`).

**Confidence:** Confirmed by reading.

**Fix direction (S):** Always compute the segment label from the known timeline.

### P30 — Saved playback loses separately downloaded subtitle tracks (painful)

**Steps:** Watch a torrent containing an MKV plus a separate SRT (no embedded subtitles). Enable the sidecar captions, save the playing torrent for offline use, wait for the download to finish, then reopen the downloaded video offline.

**Happens:** Streaming explicitly discovers and fetches matching sidecars, but saving the video targets the chosen video file. Sidecars are treated as stream-owned evictable files. Opening the completed local video never calls the stream sidecar discovery; the viewer loses the reliable access to the subtitle they used while streaming. If mpv auto-discovers an adjacent compatible subtitle it may still be available, but it is not retained by the save contract.

**Expected:** Saving the playing video preserves its selected subtitles for offline playback, or explains that the subtitles are unavailable offline before saving.

**Cause:** `lib/player/stream/torrent_playback_loading.dart:226–243` (`_openStream`) calls `subtitles.watch`; `lib/player/stream/subtitles.dart:158–164` (`watch`) intentionally fetches sidecars as evictable data. `lib/library/stream_download.dart:60–104` (`offer`) saves a ReusableTorrent for the video file. `lib/player/stream/torrent_playback_loading.dart:6–53` (`_playLocal`) has no corresponding sidecar discovery.

**Confidence:** Confirmed by reading for persistence contract; check a sidecar-only release after eviction and restart to establish native auto-discovery outcome.

**Fix direction (M):** Include selected subtitle assets in the offline download ownership and discover them on local playback.

### P35 — Seek preview can show an old scene under the new timestamp (painful)

**Steps:** Hover at a downloaded scene, then move far ahead to another target while playback is busy or when the preview decoder cannot extract a frame. Leave the pointer at the new target.

**Happens:** The prior scene remains visible under the new target's time label even after extraction fails. The retained image can mislead someone using the picture to locate a particular scene. Known unavailable coverage clears the frame eventually; busy or extraction-failure paths can keep it until pointer exit.

**Expected:** A preview at a different time is visibly pending, or the old frame disappears after failure. Its timestamp should represent the frame shown.

**Cause:** `lib/player/preview/controller.dart:69–107,126–130,221–250` (`request`, `_run`) intentionally keeps the previous preview; `lib/ui/pages/player/seek_bar.dart:229–239` (`build`) labels the current hover fraction independent of `framePosition`. `test/player/preview_controller_test.dart:156–185` explicitly verifies retention after failed extraction.

**Confidence:** Confirmed by reading, including the test that asserts the current behavior.

**Fix direction (S):** Preserve the deliberate flicker reduction, but distinguish stale frames from ready previews and clear stale frames on terminal extraction failure.

## Episodes, autoplay, credits and sleep

### P1 — Long seasons silently skip episodes at the queue limit (broken)

**Steps:** Start a season with 300 episodes. Let episode 100 finish, or start directly at episode 200 and finish it. There is a following season.

**Happens:** The queue has no cursor for later pages in the same season. Episode 100 can advance to the next season, or a single-season series can appear finished. Starting at a requested episode exactly on a page boundary similarly misses its immediate successor.

**Expected:** Queue extension fetches the next page of the current season before moving to the next season.

**Cause:** `lib/player/queue_builder.dart:51–54,132–164,167–192` (`_episodes`, `_season`, `extend`). `_episodes` stops at 100 or the page containing the requested item; `_season` retains only `nextSeason`. `lib/player/session.dart:192–199,216–219` (`next`, `jump`) extends by season. `test/player/queue_builder_test.dart:59–66` explicitly asserts the 100-item initial window; its late-episode test starts at 180, avoiding the page boundary. The bound is deliberate; the skipped continuation is a consequence of discarding the cursor.

**Confidence:** Confirmed by reading, including the existing test fixture of 300 episodes.

**Fix direction (M):** Preserve a current-season continuation cursor in the queue and fetch further pages before advancing seasons.

### P2 — Autoplay stops when next-season metadata arrives after the episode ends (annoying)

> **Correction on review:** lowered from broken. The next season starts loading when the last loaded episode becomes current (`jump`, `_resolve`), so it normally has the whole episode to arrive. This needs a start or seek close to the end, or a very slow connection.

**Steps:** Watch the final loaded episode while the queue extends. Let playback finish before metadata returns.

**Happens:** Completion sees no known next item, enters EndScreen, and never requests advance when the extension succeeds. Once the new season arrives, Play next appears but playback stays stopped despite autoplay being enabled.

**Expected:** Autoplay should continue once the pending next item becomes available, unless cancelled or the sleep timer claims the ending.

**Cause:** `lib/ui/pages/player/player_page.dart:152–176` (`_onCompleted`) tests `queue.next` only; `lib/player/session.dart:264–286` (`_extend`) advances only if `_advanceFrom` was set by `next()`. Prefetch from `jump` and `_resolve` uses `thenAdvance: false` and the subsequent UI update does not handle completion again.

**Confidence:** Confirmed by reading. `test/player/session_race_test.dart` covers next/extension coalescing but the completion handler never queues the intent here.

**Fix direction (M):** Record a cancellable completion advance intent when the next item is still resolving and consume it when that item's identity becomes known.

### P18 — Up next says it will autoplay despite an end-of-video sleep timer (painful)

**Steps:** Set Sleep timer to End of video and wait for the Up next overlay, especially detected credits well before EOF.

**Happens:** The card shows an autoplay countdown and progress to zero; advancement is deliberately suppressed by the sleep timer. At EOF the player stops. During credits the card can remain at zero for minutes.

**Expected:** Show the timer stopping playback, with no automatic-next countdown.

**Cause:** `lib/ui/pages/player/player_chrome.dart:223–241` (`_UpNextSlot.build`) computes countdown only from skip settings and segments; `lib/ui/pages/player/player_page.dart:164–175,190–191` (`_onCompleted`, `_creditsRolling`) checks the sleep timer.

**Confidence:** Confirmed by reading.

**Fix direction (S):** Derive card countdown and actual advance eligibility from the same state, including timer intent.

### P19 — Compact playback autoplays with no opportunity to decline the current transition (painful)

**Steps:** Watch a series in portrait, short landscape or mini player with autoplay on. Decide during the final seconds to stop after this episode.

**Happens:** The Up next card, including its dismissal action, is intentionally hidden in these layouts. At EOF the player advances anyway. The viewer must find Sleep timer → End of video or stop playback before the file ends.

**Expected:** A compact cancel-next control when autoplay is about to advance.

**Cause:** `lib/ui/pages/player/player_layout.dart:91–93` (`showUpNextCard`); `lib/ui/pages/player/player_chrome.dart:93–97` (`build`); `lib/ui/pages/player/player_page.dart:164–175` (`_onCompleted`). The docs `docs/playback/SKIP_INTRO_CREDITS.md:41–46` deliberately defer early advancement when the card is hidden, but EOF advancement has no corresponding cancellation.

**Confidence:** Confirmed by reading.

**Fix direction (M):** Offer a small cancel-next affordance near EOF in compact and mini views, without early credit advancement there.

### P20 — Previous previews a different episode but restarts the current one (annoying)

**Steps:** Midway through episode 4, hover Previous. See episode 3's still and name. Press Previous expecting episode 3.

**Happens:** Playback seeks to the beginning of episode 4. A second press then goes to episode 3. This is deliberate transport behavior, but the preview promises a particular destination.

**Expected:** Label the first action Restart episode 4 or make the preview match the actual target.

**Cause:** `lib/ui/pages/player/bottom_bar.dart:142–147` (`_row`); `lib/ui/pages/player/next_peek.dart:40–60` (`QueueControl.build`); `lib/ui/pages/player/player_actions.dart:189–195` (`previous`); `lib/player/engine.dart:243–244` (`pastStart`).

**Confidence:** Confirmed by reading.

**Fix direction (S):** Use current position to choose the icon, preview and accessible destination label.

### P21 — Episode panel cannot browse the offline queue it is actually playing (painful)

**Steps:** Download several episodes, go offline with the season catalogue absent from cache, start a downloaded episode, and open Episodes.

**Happens:** The session has a playable downloaded queue, but the episode panel independently fetches metadata and shows its error instead of those playable entries. The next/previous transport remains available according to the downloaded queue.

**Expected:** Show locally playable episodes and offer retry for the missing full listing.

**Cause:** `lib/player/session.dart:299–314` (`_resolveOrDownloaded`) falls back to `downloadedQueue`; `lib/ui/pages/player/episodes_panel.dart:89–91,176–179,186–213` (`build`, `_seasonList`) chooses the separate season provider whenever it exists, even when it fails. `_queueList` is already available but is only reached when there is no season state or the queue is not episodes.

**Confidence:** Confirmed by reading; requires an uncached season metadata failure to reproduce.

**Fix direction (M):** Present queue/local entries separately or merge them into the failed/partial catalogue list.

### P29 — Autoplay can try an episode that has not aired yet (painful)

**Steps:** Finish the latest episode of a currently airing series whose listing already includes the next week's episode.

**Happens:** The episode panel correctly disables the future episode, but the queue includes every returned episode regardless of release date. Next and autoplay can attempt to find a torrent for the unaired episode and present a generic torrent failure instead of saying the viewer is caught up.

**Expected:** Queue advancement respects the same aired-episode eligibility as manual episode selection, with a clear caught-up state.

**Cause:** `lib/player/queue_builder.dart:167–183` (`_episodes`) maps every item to playback; `lib/ui/pages/player/episodes_panel.dart:237–248` (`_episodeRow`) blocks future dates; `lib/ui/pages/player/player_page.dart:164–175` (`_onCompleted`) advances based on `queue.next`; `lib/player/stream/torrent_playback_sources.dart:156–159` (`_playSearched`) reports a generic missing torrent.

**Confidence:** Confirmed by reading for a catalogue response containing future-dated episodes. The presence of those episodes in actual IMDb results depends on the title.

**Fix direction (M):** Use the same eligibility rule in queue construction and advance, retaining information about the next air date for the end screen.

### P31 — Returning to the desktop app can undo a sleep timer expiry (painful)

**Steps:** On desktop enable Pause when leaving the app, set a 15-minute sleep timer, leave the app so playback pauses, and return after expiry.

**Happens:** FocusPlayback remembers that it paused playing media and attempts Play when focus returns. The sleep timer pauses the already paused player and sets its autoplay hold, but the focus controller calls native Play directly, bypassing that hold. Playback resumes despite the timer having stopped it.

**Expected:** A timer that expired while away requires an explicit viewer Play action.

**Cause:** `lib/player/focus_playback.dart:22–34` (`change`) stores `_resume`; `lib/player/sleep_timer.dart:78–99` (`_expire`) sets `_holding`; `lib/ui/pages/player/player_page.dart:59–63,75–80,259–262` (`_focusPlayback`, `_canAutoplay`, lifecycle listener) checks the sleep hold for new opens only, and supplies direct native pause/play to FocusPlayback.

**Confidence:** Confirmed by reading; native foreground timing should be checked on desktop with the timer expired before returning.

**Fix direction (M):** Route focus resume through the shared playback intent and invalidate the resume request on timer expiry.

### P37 — Queue playback bypasses the confirmation for a closest torrent match (painful)

**Steps:** Set 1080p and leave torrent review on. Start an episode which has a 1080p release; allow Next or autoplay to advance to an episode available only in 720p or an unknown resolution.

**Happens:** The player takes the best available torrent and opens it without the warning or confirmation that the same episode would show when launched from its title page. This can unexpectedly change quality or transfer size. A regular origin Play uses `TorrentMatch` to distinguish compromises and only permits exact-match automatic actions.

**Expected:** Make compromises visible and give the viewer a chance to choose a source at queue advancement, consistent with their review preference. A queue-specific uninterrupted playback option could deliberately allow compromises.

**Cause:** `lib/player/launch.dart:313–333` (`_run`), `lib/torrents/match.dart:41–65` (`forCandidate`, `exact`); `lib/player/session.dart:192–219` (`next`, `jump`) moves the state directly; `lib/player/stream/torrent_playback_sources.dart:134–161` (`_playSearched`) selects the best without judging preference compromises; `lib/media/finder.dart:86–99` (`resolvePlayback`) only returns the resolution. `lib/player/engine_tracking.dart:122–132` (`_warmNext`) correctly warms exact matches only, but the eventual open bypasses that condition.

**Confidence:** Confirmed by reading. Directly choosing an episode from the queue also bypasses the launch warning when it is already in the queue.

**Fix direction (M):** Make launch and queued source selection share preference handling, exposing an in-player review state for compromises.

## Fullscreen, compact player and input

### P3 — The TV mini player cannot receive remote focus (broken)

**Steps:** On Android TV, dock the player using the top bar and try to reach it with D-pad to expand or stop playback.

**Happens:** The mini chrome defines a remote-focus and Select handler, but its entire subtree is excluded from focus when the view is mini. Touch and mouse can expand it; a standard remote cannot reach the same controls via focus.

**Expected:** The mini player is an accessible focus target while app navigation remains usable.

**Cause:** `lib/ui/pages/player/player_page.dart:291–295` (`build`) wraps all player contents in `ExcludeFocus(excluding: view == PlayerView.mini)`; `lib/ui/pages/player/mini_chrome.dart:79–94` (`build`) attempts to make the card remote-focusable. `lib/ui/pages/player/player_host.dart:27–29` (`build`) supplies only a hardware I shortcut for docked expansion.

**Confidence:** Confirmed by reading. `test/ui/player_mini_shortcut_test.dart` exercises I and text input, not the TV remote path.

**Fix direction (M):** Exclude full-player shortcuts while docked without excluding the remote mini-card focus and its controls.

### P22 — Controls can hide while keyboard or remote focus is on them (painful)

**Steps:** Navigate the fullscreen bottom bar with Tab or D-pad. Stop on a control to read its label or decide which action to take while video plays. Wait for the idle timeout.

**Happens:** Visibility depends on pointer hover, activity timer, pause and open panel only. Focus is excluded as soon as the bars fade. The viewer loses the focused action and must wake the bar and navigate again.

**Expected:** Preserve controls while a viewer is interacting by focus and restore the last focused control when waking them.

**Cause:** `lib/ui/pages/player/player_ui.dart:62–86` (`controlsVisible`, `wake`); `lib/ui/pages/player/bar_visibility.dart:37–50` (`build`); `lib/ui/pages/player/player_input.dart:50–59` (`_handle`) wakes only when keys reach its ancestor.

**Confidence:** Confirmed by reading of visibility conditions; needs a run to verify Flutter's resulting focus destination and repeat behavior on TV.

**Fix direction (M):** Track interaction focus distinctly from stage focus and pin chrome or restore focus appropriately.

### P23 — Volume expansion can squeeze or clip other controls on intermediate-width bars (annoying)

**Steps:** On desktop narrow the width until the bottom bar is nearly full, then hover or focus Volume to expand its slider.

**Happens:** The fit calculation budgets one small control plus a gap, while the actual slider adds 88 pixels plus a gap. The row is clipped and the episode chip can disappear despite being classified as shown. The More menu meanwhile omits controls classified as shown.

**Expected:** Expanding volume should reflow the fit calculation or overlay its slider, keeping all actions reachable.

**Cause:** `lib/ui/pages/player/bar_fit.dart:23–29,38–60` (`extent`, `fitBar`); `lib/ui/pages/player/volume_control.dart:24–28,60–70` (`_open`, `build`); `lib/ui/pages/player/bottom_bar.dart:75,156–188,224–234` (`_row`); `lib/ui/pages/player/next_peek.dart:184–189` (`EpisodeChip.build`).

**Confidence:** Needs a run in the app to find the exact width crossing and confirm which controls clip with both theme variants and text scale.

**Fix direction (M):** Include expanded slider width in layout or use an anchored overlay; assert controls remain available while it is open.

### P24 — Shortcut help omits real behavior and platform restrictions (polish)

**Steps:** Open keyboard shortcuts on a desktop; compare Previous, Esc, and the focused seek bar's Home/End. On a keyboard attached to a TV or unsupported PiP platform, try the listed commands.

**Happens:** The dialog describes Esc as closing a panel or leaving fullscreen, but another Esc docks playback. Previous actually restarts playback first. The focused seek bar supports Home/End but the dialog omits them. The O handler runs even if PiP is unsupported and silently returns. Remote directional keys are focus navigation, with a separate 10-second seek on focused timeline rather than the listed keyboard five seconds.

**Expected:** The shortcut legend identifies context-specific behavior and unsupported actions.

**Cause:** `lib/ui/pages/player/shortcut_map.dart:8–65` (`shortcutGroups`), `lib/ui/pages/player/player_input.dart:37–145` (`_handle`), `lib/ui/pages/player/player_actions.dart:189–205` (`previous`, `back`), `lib/ui/pages/player/seek_bar.dart:258–285` (`_key`), `lib/ui/shared/player_view.dart:63–69` (`popOut`). All other listed binding letters, shifted keys and digit jumps correspond to handlers.

**Confidence:** Confirmed by reading.

**Fix direction (S):** Update the legend and expose contextual availability; include the focused timeline shortcuts.

### P25 — A failed pop-out attempt has no explanation (annoying)

**Steps:** Request Pop out on a supported platform with system picture-in-picture unavailable or rejected, e.g. Android denies entry. Alternatively use O on an unsupported platform.

**Happens:** The provider restores the old view or returns immediately. There is no error toast or player feedback. PlayerActions also clears its fullscreen flag before asking to pop out; a failed transition can leave fullscreen UI state out of sync.

**Expected:** Explain that the window could not be opened and preserve the previous view/fullscreen state.

**Cause:** `lib/ui/shared/player_view.dart:63–69` (`popOut`); `lib/ui/pages/player/player_actions.dart:218–222` (`popOut`); `lib/ui/pages/player/player_input.dart:115` (`_handle`).

**Confidence:** Confirmed by reading for missing feedback; needs a native refusal to check actual fullscreen state.

**Fix direction (S):** Return a pop-out outcome to the action and update fullscreen state only after success.

### P32 — Pause when leaving the app is ignored on Android even without an active PiP window (painful)

**Steps:** Enable Pause when leaving the app on Android, turn off system picture-in-picture permission or use a device without PiP support, start playback and leave the app.

**Happens:** The setting is disabled for all Android playback by the `systemControls` flag, which is always true on Android even if no PiP window exists. MediaKit's own background-pause option is disabled too. Audio/video can continue in the background despite the setting.

**Expected:** Suppress focus pausing only when system PiP really opened; otherwise respect the setting.

**Cause:** `lib/ui/pages/settings/sections/streaming_section.dart:94–104` (Pause when leaving the app tile) promises pause except pop-out; `lib/ui/pages/player/player_page.dart:70–73,271–276` (`_pauseOnFocusLoss`, `build`) checks capability instead of active view and disables MediaKit pausing; `lib/ui/shared/android_pip.dart:27–31,40–46` (`supported`, `systemControls`, `enter`) returns static true and checks actual platform capability only at entry.

**Confidence:** Confirmed by reading of the setting gate; verify Android lifecycle behavior with denied PiP permission, as the OS may also suspend playback independently.

**Fix direction (M):** Resolve active PiP and lifecycle transitions before deciding whether to pause, with a defined fallback when entry fails.

## Diagnostics and recovery

### P26 — Minimizing while recording stats ends the recording (painful)

**Steps:** Start a diagnostic recording to capture an intermittent stall. Switch into mini player or pop-out, wait for the problem, then expand and try to stop/export.

**Happens:** NerdStats is only mounted in the full view. Minimizing disposes the recorder and keeps an unexported recording on disk. Expanding recreates a fresh recorder, so the stall in the mini view was never captured. Hiding the Stats panel inside full view does preserve the recording.

**Expected:** An active playback diagnostic continues across view changes and can be exported afterward.

**Cause:** `lib/ui/pages/player/player_page.dart:398–412` (`build`); `lib/ui/pages/player/nerd_stats.dart:56–66,94–103` (`_recorder`, `dispose`); `lib/ui/pages/player/player_ui.dart:35–48` (`statsRecording`, `setStatsRecording`).

**Confidence:** Confirmed by reading.

**Fix direction (M):** Own the recorder at the playback-session level and attach the stats readout independently.

### P33 — Starting another stats recording silently destroys an unexported one (annoying)

> **Correction on review:** lowered from broken. The loss is real, but it only affects stats for nerds recordings.

**Steps:** Record an intermittent failure, stop recording, then press Record again or Export the last 15 minutes before saving the first recording.

**Happens:** The prior recording is replaced immediately. Its samples are no longer reachable or kept on close. Discard asks for confirmation, but these two alternative ways of destroying it do not.

**Expected:** Save, preserve or confirm replacement of the unexported recording.

**Cause:** `lib/ui/pages/player/nerd_stats.dart:106–117,119–134,234–248` (`_toggleRecording`, `_recent`, `_discard`, `_panel`); `lib/ui/pages/player/stats_recorder.dart:55–73,82–88` (`_begin`, `start`, `recent`, `keepIfUnexported`) owns one recording slot and only keeps its current occupant.

**Confidence:** Confirmed by reading.

**Fix direction (S):** Use the same unsaved-recording protection before replacing the current diagnostic recording, or keep it automatically first.

### P34 — Recovery cannot be reached after a local file fails during its initial open (painful)

> **Correction on review:** lowered from broken. `_fail` does drop `localFile`, but nobody has shown that a damaged file makes the native open throw rather than report an error later. Check that in the app.

**Steps:** Start playback of a finished download whose file exists but whose header is unusable. Have native open throw before it returns rather than emit an asynchronous error after open.

**Happens:** The catch invokes the generic `_fail` path, which discards `localFile` from the status. The player therefore skips the dedicated LocalPlaybackProblem verification/recovery controls, offers generic Try again, and retries the same damaged source. If native open returns and later reports an idle error, the separate `_unplayable` path correctly retains the local path and offers recovery.

**Expected:** Both native failure timings produce the same local-file recovery options.

**Cause:** `lib/player/stream/torrent_playback_sources.dart:73–85` (`_playSaved`) catches the initial open; `lib/player/stream/torrent_playback_failures.dart:52–78` (`_fail`) creates a fresh status without local file; `lib/player/stream/torrent_playback_failures.dart:33–43` (`_unplayable`) uses `copyWith` instead. `lib/ui/pages/player/player_page.dart:452–474` (`_failure`) requires `stream.localFile` to reach local-file recovery.

**Confidence:** Confirmed by reading of the exception branch; test actual native open failure timing with damaged fixtures on each supported platform.

**Fix direction (M):** Preserve the local source identity and route all local open failures into the same verification/recovery state.

## Needs checking in the running app

- P7, P22, P23: actual Flutter focus traversal, pointer hover and layout on Android TV and desktop, including short windows and large text. P3 is already structurally excluded from focus.
- P6, P13: slow startup and seek position events with native mpv and real torrents. Repeat forward/back keys quickly during a stall and check whether the latest requested seek wins.
- P25: PiP denied by Android system and desktop window-manager failures, Android dismiss versus expand lifecycle ordering, external fullscreen exits, and pop-out close/restore across monitors.
- Midstream native decoder failure (audio-only, frozen image, unsupported video codec) where mpv reports an error without becoming idle. `lib/player/stream/playback_errors.dart:34–49` gates recovery on idle-active; confirm whether a persistent unusable playback state can survive that gate.
- Explicit download deletion during playback, physical missing files, verified partial/damaged files, and recovery from read errors. Check actual platform file handles, shared torrent owners, and whether a recovery attempt preserves position and chosen file.
- Rapid repeat transport input, media keys and D-pad focus on seek bar, settings rows, torrent search text and overflow actions. Confirm the keyboard legend's bindings after child focus consumes keys.
- Real subtitle/audio switching, native attachment errors, subtitle timing and per-item language selection across different releases, including presentation on narrow windows. Verify audible amplification at 175% and 200% separately from the persisted/native numeric value.
- Sleep timer expiry while system PiP is active, while app is backgrounded and while an open is in progress. Check pause-on-focus-loss interaction on returning to foreground and whether selecting a new episode clears or retains the intended sleep timer.
- P38 and resume after crash or quit, including unflushed history writes; test paired-device handoff when source disappears midway and the destination is still preparing. Verify sink readiness before source pause and check fallback with a different cut of the episode.
- Native screenshot save-dialog behavior on Android TV and refusal/cancellation on desktop; check actual saved frame and filename position near an episode transition. Verify stats recording retention on abrupt quit and export feedback on every platform.

## Checked and fine

- Launch dismissal goes through `LaunchHost._show` to cancel the matching request; asynchronous launch results have cancellation-token identity guards. Exact match with review disabled starts immediately, close matches require confirmation. A missed search offers title correction; filtering all results offers Clear filters.
- Explicit torrent preparation and streaming have generation guards, cleanup serialization and cancellation. Storage errors and terminal engine failure avoid cycling through every candidate. Viewer choice holds the automatic-switch timer. Manual source change preserves the current reported position in ordinary streaming.
- Resume uses saved release and settings-derived history position, with explicit per-session start taking priority on first open (`engine_provider.dart:44–57`). History captures pause/end and closes through `ProgressTracker.flush`; periodic device-local recovery checkpoints are separate from synced history. Identical paused snapshots are intentionally not saved again to avoid overwriting newer handoff progress.
- Seek requests invalidate cache ranges and prioritize the current stream; seeking is clamped to duration for relative and fractional controls. Preview is gated by source availability and buffering; no peer preview is deliberate. Drag commit on release avoids continuous native seeking during ordinary scrubbing.
- Volume preferences, touch slider, desktop hover slider, arrow keys and native initialization all use the same 200% maximum; normal speed and supported discrete speed list are available. The touch volume settings remain reachable even without desktop hover. Existing preferences and settings-panel tests cover numeric bounds.
- Audio defaults are resolved once tracks arrive and per-item manual selections are remembered by track preference; numeric IDs alone are not carried to a different file. Subtitles expose embedded and torrent-sidecar tracks with loading and failure status. Native selection is polled in track menus. Tests and comments distinguish transient sidecar transfer errors from permanent attachment failure.
- Credits countdown restarts after seeking into or within credits, pauses with video position, and holds early advancement when a panel or compact view hides the prompt. Known post-credit scenes prevent an early advance. Skip Button checks the current item's identity and segment containment before acting on a fading/outgoing button.
- Queue selection has request and extension guards; rapid duplicate extension requests coalesce. Episodes can browse other seasons and offer season and individual download controls. Current episode and series names link back to their catalogue pages, and the top bar has a download control for the playing item. Collection/group-download behavior was outside this audit's findings.
- In full view the player's underlying application is inert; mini preserves the same mounted engine rather than recreating it. I expands mini without being stolen from an editable text field, covered in `test/ui/player_mini_shortcut_test.dart`. Internal mini corner drag snaps to a safe margin and supports touch, mouse and pan cancellation.
- Basic screenshot flow serializes captures, handles absent frames, cancellation and save exceptions. Stats export catches failures and asks before discarding unexported data. Playback errors gate recovery on the owning generation so an old error does not reload a new item.
- Handoff opens the receiver paused, checks item/request identity, peer identity, duration and video width before claiming readiness; failed preparation restores transferred preferences if still owned. See `lib/player/continuity_receive.dart`.

## Deliberate behaviour worth reconsidering

- P1: the bounded queue window is explicitly tested; continuation beyond it must still be possible.
- P19: early credits advancement is disabled when the Up next card cannot be dismissed. Natural EOF autoplay still needs a reachable cancel control in those layouts.
- P35: seek previews deliberately retain the last frame during a replacement request and after extraction failure. Show pending/stale state so the frame cannot be mistaken for the new timestamp.
- P20: Previous intentionally restarts the current item after three seconds. The preview should reflect that decision.
- P37: queue playback intentionally chooses the best available release without launch review. Quality compromises are a case where uninterrupted playback can conflict with explicit torrent preferences.
- Manual audio/subtitle choices apply to the item, with language defaults on the next episode. This avoids incorrect numeric track IDs across releases. A viewer watching a long series with a preferred alternate dub or subtitles may need to repeatedly select it; consider an explicit series-level language preference instead of automatic numeric-track carry-over.
- Intro/recap dismissal and skipping are remembered for the current item (`PlayerUi.handleSkip`, `itemChanged`; documented in `docs/playback/SKIP_INTRO_CREDITS.md:54`). Rewinding into the intro after declining the auto-skip therefore does not offer it again. A manual Skip option on a revisited segment would avoid another scrub without restarting the automatic countdown.
