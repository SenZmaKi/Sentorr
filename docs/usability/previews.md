# Preview cards usability audit

## Summary

| Severity | Count |
| --- | ---: |
| Broken | 3 |
| Painful | 2 |
| Annoying | 18 |
| Polish | 1 |
| Total | 24 |

The five most worth fixing are V1 (removing a title from a list through a hover preview can fail after confirmation), V2 (tablet list menus disappear as soon as they open), V3 (phone list menus outlive their state), V4 (preview actions cannot be reached using keyboard or TV remote), and V8 (the first wheel movement over a preview is swallowed).

Source audit only. Existing tests and installed Flutter and Riverpod sources were read. No application or tests were run. The findings below exclude the existing player and downloads audit findings, the supplied known issues, and the concurrent collection/group-download work.

## Changing lists and opening other controls

### V1 — Removing a title from a list fails after the preview disappears (broken)

- **Steps:** On desktop, hover a listed movie in Search or Home. Open its bookmark menu, choose Remove from lists, move to the confirmation, wait for the card to disappear, and confirm.
- **Happens:** The confirmation can outlive the ListButton that opened it. On accepting, the callback reads the disposed widget's ref and raises an error instead of removing the title. The global error reporter can show an Unexpected error toast. The title stays on the list.
- **Expected:** The confirmed removal succeeds even if the preview has closed.
- **Cause:** `lib/ui/components/list_button.dart:45–51,102–114` (ListButton, removeFromLists) reads ref after awaiting confirmation. `lib/ui/components/adaptive_menu.dart:104–107` releases the preview when the menu closes. `lib/ui/components/hover_preview.dart:103–111,216–228,260–278` removes the overlay after the pointer leaves. The modal barrier takes the hover away; Flutter's MenuItemButton closes its menu before running onPressed (installed SDK, material/menu_anchor.dart, _MenuItemButtonState). Flutter Riverpod 3.4.3's ConsumerStatefulElement._assertNotDisposed in core/consumer.dart:469–478 rejects use of an unmounted ref.
- **Confidence:** Confirmed by reading. Check the native mouse exit timing when the confirmation covers the pointer.
- **Fix direction (S):** Acquire the list notifier before opening the confirmation and retain the title identity. Allow the confirmation to complete independently of the card.

### V2 — The list menu cannot be used from a tablet preview (broken)

- **Steps:** On an Android tablet in a medium or wide layout, long-press a poster and tap its bookmark icon.
- **Happens:** The bookmark opens an anchored menu belonging to the preview. The same tap unconditionally removes the preview's dialog route in a microtask, taking the anchor and menu with it.
- **Expected:** The menu stays available until a selection or dismissal.
- **Cause:** `lib/ui/components/preview_sheet.dart:23–35,49–57,77–85` (showPreviewSheet, _CloseOnTapState.build); `lib/ui/components/adaptive_menu.dart:47–48,81–90,103–132` (AdaptiveMenu.asSheet, _AdaptiveMenuState.open). Only compact touch menus use another route. The hover-only keepOpen hooks cannot protect the sheet. Flutter NavigatorState.removeRoute (widgets/navigator.dart:5730–5751) immediately removes the specified route and disposes it.
- **Confidence:** Confirmed by reading.
- **Fix direction (M):** Give preview sheets an explicit menu lifecycle or use a separately owned menu route. Close the preview only once the chosen command has been dispatched safely.

### V3 — Phone preview menus stop updating and some actions fail (broken)

- **Steps:** On a compact Android phone, long-press a Watching series poster. Open the list menu and toggle notifications twice, enable automatic downloads, or choose Remove from lists and accept the confirmation.
- **Happens:** The menu is a separate bottom sheet, so it survives removing the preview route beneath it. Its entries were owned by the disposed AdaptiveMenu. Checkmarks stop updating. The callbacks retain the values from opening (the second toggle can set the same value again); enabling downloads can fail when reading the disposed ref after saving the setting. Removal can fail even before the confirmation opens because its context was disposed. Basic list changes capture a notifier and can still succeed, making this especially confusing.
- **Expected:** Each toggle updates visibly and each confirmation works through completion.
- **Cause:** `lib/ui/components/preview_sheet.dart:24–35,77–85` (_CloseOnTapState.build); `lib/ui/components/adaptive_menu.dart:58–75,81–90,138–181` (_entries, dispose, _SheetMenu); `lib/ui/components/list_button.dart:32–51,72–95,102–114` (ListButton._episodeActions, removeFromLists). Flutter ChangeNotifier.dispose clears its listeners, and Riverpod rejects reads on an unmounted ref. The retained menu callbacks and its ValueListenable therefore cannot be treated as live state.
- **Confidence:** Confirmed by reading.
- **Fix direction (M):** Let the menu route own its provider subscriptions and command context, or keep the preview alive until the menu closes. Test repeated toggles and confirmation after the source tile disappears.

### V4 — Keyboard, TV remote and screen-reader users cannot open the preview actions (painful)

- **Steps:** Navigate to a Search poster with Tab or a TV remote. Try to read the synopsis, change its list or download it without opening the title page. With a screen reader, try to reach the controls in an already open desktop hover preview.
- **Happens:** Focus changes the tile appearance and activation opens its title. There is no focus action to open the preview. Remote mode also removes the poster's independent play glyph. Hover card descendants cannot receive focus or expose semantics, including their buttons. The user has to navigate through a full page for these actions.
- **Expected:** A focusable, named action opens a preview or equivalent action menu using Select/Enter or an accessible command.
- **Cause:** `lib/ui/components/hover_preview.dart:137,184–201,294–297,354–365` (_isMouse, _hoverTrigger, _overlay, build); `lib/ui/components/interactive.dart:110–120` (Interactive shortcuts); `lib/ui/components/artwork_frame.dart:40–44,66–80` (ArtworkFrame.build); `lib/ui/shared/layout/adaptive.dart:12–23` (InputMode). Flutter ExcludeFocus explicitly sets descendantsAreFocusable false (widgets/focus_scope.dart:962–999).
- **Confidence:** Confirmed by reading.
- **Fix direction (M):** Provide a discoverable preview or actions command on focused tiles and expose the controls in the explicitly opened surface. Preserve the existing direct activation behavior.

### V5 — The pending download indicator can activate the card behind it (annoying)

- **Steps:** Start a download, reopen a title preview while it says Preparing, and press the busy download ring.
- **Happens:** The disabled download control has no tap callback, so the outer card's tap recognizer can win. It opens the title page (or starts playback for a title-page episode). A disabled control should not cause this unrelated action.
- **Expected:** Pressing the busy indicator leaves the card in place or explains what is pending.
- **Cause:** `lib/ui/components/download_button.dart:69–76,254–264` (DownloadButton.build, DownloadFace); `lib/ui/components/buttons.dart:218–224` (SIconButton); `lib/ui/components/interactive.dart:121–126` (Interactive.build); `lib/ui/components/cards/preview_card.dart:64–68` (PreviewCard.build). Flutter's GestureDetector registers a tap recognizer only when a tap callback exists; a disabled inner recognizer cannot win against the enclosing one.
- **Confidence:** Confirmed by reading.
- **Fix direction (S):** Isolate the action area from the card navigation gesture even when controls are disabled; do not dismiss a preview on a disabled action.

### V6 — A download status icon changes from download management to playback or destination navigation (annoying)

> **Correction on review:** lowered from painful. The shortcuts are deliberate and the full menu is one step away on the row or in Downloads.

- **Steps:** Hover an episode on its title page while it is downloading, then click the progress ring. Repeat with a finished local download and with a paired device's finished copy. Compare the row's download button.
- **Happens:** The preview sends an active transfer to the general Downloads destination. A checkmark starts playback, and a paired-device glyph immediately plays from the other device. The ordinary row exposes pause, cancel, verify, delete, copy here, and download instead in the equivalent menu. The preview status tooltip generally describes the state rather than the action. On touch the icon alone is ambiguous.
- **Expected:** Make the action explicit and preserve access to the relevant transfer or file-management choices.
- **Cause:** `lib/ui/components/cards/title_preview.dart:55–60,106–113` (TitlePreview, EpisodePreview) passes menu: false; `lib/ui/components/download_button.dart:69–85,181–231` (DownloadButton.build, _Look); `lib/ui/components/elsewhere_button.dart:47–87,88–116` (ElsewhereButton.build). The paired path calls `lib/ui/shared/download_actions.dart:140–155` (playElsewhere), which selects the remote source directly.
- **Confidence:** Confirmed by reading. The limited actions are deliberate.
- **Fix direction (M):** Use the same state-aware menu after repairing preview/menu ownership, or label the shortcut and offer the management menu separately.

## Opening and dismissing previews

### V7 — Long press is an undisclosed way to reach actions (annoying)

- **Steps:** As a new phone user, browse posters in Search or Home without prior knowledge of the app. Try adding a movie to a list directly from the shelf.
- **Happens:** Tapping opens the detail page. Play and info glyphs are removed in touch mode. There is no visible hint or persistent action indicating that holding the tile reveals the card. The same gesture also works on some text links, but not all visually equivalent tiles.
- **Expected:** A visible affordance or first-use hint makes the available action discoverable.
- **Cause:** `lib/ui/components/hover_preview.dart:347–365` (_showSheet, build); `lib/ui/components/artwork_frame.dart:40–44,66–80` (ArtworkFrame); `lib/ui/components/cards/poster_card.dart:50–82` (PosterCard).
- **Confidence:** Confirmed by reading. Long-press behavior itself has coverage in responsive_tablet_test.dart.
- **Fix direction (S):** Add a consistent visible More/actions target and use the long press as a supplementary shortcut.

### V8 — The first wheel movement over a preview closes it without scrolling the page (painful)

> **Correction on review:** rating kept, and the scope is wider than written. The card only listens for `PointerScrollEvent`. Trackpads that send pan/zoom events, such as on macOS, neither close the card nor reach the page beneath, so scrolling should do nothing until the pointer leaves the card. Confirm in the app.

- **Steps:** Move around a poster shelf with a mouse wheel, stop until a preview opens, then wheel again over the card.
- **Happens:** The wheel signal is received by the overlay's Listener and merely dismisses the card. The underlying scrollable was excluded from the hit test. A subsequent wheel event can scroll the page. A series of small, discrete wheel movements repeatedly loses its first movement when cards have opened.
- **Expected:** The same movement both dismisses the card and scrolls the underlying content.
- **Cause:** `lib/ui/components/hover_preview.dart:291–305` (_overlay). The card's Interactive is opaque to hit testing (`lib/ui/components/interactive.dart:121–126`). Flutter overlay.dart:1137–1152 stops hit testing at the first hit child; the underlying scrollable cannot receive that pointer signal. The comment says the wheel is meant for the row beneath but does not forward the event.
- **Confidence:** Confirmed by reading. Trackpad pan/zoom events are counted for opening intent but the open card's listener only handles PointerScrollEvent.
- **Fix direction (M):** Close the card and delegate the scroll gesture to the intended ancestor scroll position; handle trackpad pan/zoom consistently.

### V9 — Clicking ordinary preview content can start playback (annoying)

> **Correction on review:** lowered from painful. It matches what clicking the episode row itself does, and the launch can be cancelled.

- **Steps:** Hover an aired episode on its series title page. Click the synopsis, rating, or image while trying to inspect it. Compare the same click on its name preview in Downloads or Home.
- **Happens:** Title-page previews invoke playback anywhere on the card. The general preview contract describes that area as opening details. The explicit Play episode button and the entire surface are equivalent launch targets. In other locations the same gesture opens a title page.
- **Expected:** Playback requires the clearly named play action. Details have consistent behavior across previews.
- **Cause:** `lib/ui/pages/title/episode_list.dart:176–183` (EpisodeList._row) assigns onOpen: play. `lib/ui/components/cards/preview_card.dart:10–12,64–68` (PreviewCard.build) makes the whole card tappable. `lib/ui/components/title_link.dart:42–49,71–83` (TitleLink) instead opens the episode destination.
- **Confidence:** Confirmed by reading.
- **Fix direction (S):** Make the title-page preview explicitly informational outside its action area. Avoid changing the ordinary episode row's direct-play behavior.

### V10 — An unaired episode's preview closes without any explanation (annoying)

- **Steps:** Open an upcoming episode on a title page by hovering its still or long-pressing the row. Tap its artwork or title in the preview.
- **Happens:** The Play episode button is disabled and download is absent, correctly. The rest of the card still advertises an interactive surface with a click cursor and a no-op onOpen. Any tap dismisses the preview; nothing else happens.
- **Expected:** An upcoming episode preview stays readable and clearly shows its release status and available actions.
- **Cause:** `lib/ui/pages/title/episode_list.dart:129–133,176–183` (EpisodeList._row); `lib/ui/components/cards/preview_card.dart:64–68` (PreviewCard); `lib/ui/components/hover_preview.dart:303–305` (_overlay); `lib/ui/components/preview_sheet.dart:77–85` (_CloseOnTapState).
- **Confidence:** Confirmed by reading. The no-op is deliberate.
- **Fix direction (S):** Permit a null onOpen and remove the active cursor and automatic dismissal for informational content.

### V11 — Short desktop windows can cut off the controls themselves (annoying)

> **Correction on review:** lowered from painful. Actions come before the synopsis, and at the 480-high minimum window with normal text they should still fit. It needs large text or wrapping to cut them off.

- **Steps:** Make the desktop window short, with a wide poster shelf and large text. Hover a title whose Continue button wraps or whose episode information occupies several lines.
- **Happens:** The whole card is capped to overlay height minus 16. The internal card is vertically unconstrained and clipped from the top. Artwork takes 16:9 of the width before any metadata or buttons. At width 400 that alone uses 225 logical pixels. The control wrap can then be below the clip; no scrollbar or keyboard access can reach it. The test for the very short window checks for a PreviewCard and no exception, which does not establish that its controls are visible.
- **Expected:** Short windows prioritize actionable content and scroll or shrink artwork when necessary.
- **Cause:** `lib/ui/components/preview_layout.dart:19–25` (PreviewLayout.getConstraintsForChild); `lib/ui/components/hover_preview.dart:287–290,310–323` (_overlay); `lib/ui/components/cards/preview_card.dart:78–79,120–155` (PreviewCard). Flutter UnconstrainedBox constrains only the specified axis; the vertical clip hides excess height. See test/ui/responsive_desktop_test.dart:293–320.
- **Confidence:** Confirmed by reading for the clipping behavior. The native minimum is 360 × 480 (lib/ui/shared/window_manager.dart:16,62), while the existing test uses 1280 × 420. Check the exact affected controls at the supported minimum, especially with enlarged text.
- **Fix direction (M):** Give the preview a height-aware layout with smaller artwork and accessible scrolling or switch to a compact action presentation.

### V12 — The overlay covers the tile's original play or remove action as the user approaches it (annoying)

- **Steps:** Hover a poster intending to click its Play glyph, or an editable Continue watching movie intending to click its remove X. Delay briefly to read the tile and move toward the control.
- **Happens:** After 400 ms the card relocates the actions and covers the tile. Its action set does not include that remove X. Moving inside the card keeps it open. The user must move out and return, then click before the hover delay, or use another interaction path.
- **Expected:** Hovering an existing control preserves that control's target or offers its equivalent in the preview.
- **Cause:** `lib/ui/components/hover_preview.dart:59–63,230–243,282–305` (_show, _overlay); `lib/ui/components/cards/poster_card.dart:65–83` (PosterCard); `lib/ui/components/cards/resume_card.dart:99–109` (ResumeCard); `lib/ui/pages/home/continue_shelf.dart:129–143` (ContinueWatchingShelf).
- **Confidence:** Confirmed by reading for interception; check exact overlap for different aspect ratios.
- **Fix direction (M):** Exclude existing independent controls from triggering the hover preview, or include their corresponding commands in a preview with stable targets.

### V13 — The text link under a preview has no common escape action (annoying)

- **Steps:** Open a desktop preview on an episode name or a poster near a shelf edge. Try to read or activate a covered neighbouring link. Press Escape while the pointer remains on the card.
- **Happens:** The floating card covers neighbours and captures the mouse. The hover preview has no Escape shortcut, explicit close action or outside-click dismissal. It only closes on pointer exit, wheel, pointer-up or a lifecycle change, so the user has to move away and return. This particularly affects title links, whose hover trigger is the text itself.
- **Expected:** Escape dismisses this transient surface without requiring navigation or scrolling.
- **Cause:** `lib/ui/components/title_link.dart:69–90` (TitleLink); `lib/ui/components/hover_preview.dart:203–228,282–305,354–365` (_scheduleHide, _overlay, build). ExcludeFocus prevents the card from accepting its own shortcuts.
- **Confidence:** Confirmed by reading; the exact global Escape behavior varies by host page.
- **Fix direction (S):** Register a scoped close-preview action at the overlay owner and suppress immediate reopening until pointer intent is renewed.

## What a preview promises

### V14 — Clicking a series preview from a season heading can continue a different season (annoying)

- **Steps:** Open the Downloads page or Continue watching where a series link identifies season 2, but the series's most recent watching history is in season 3. Hover the series name and choose its primary action.
- **Happens:** Opening the card routes to season 2, while Play/Continue uses the whole show's current pickup. This can be a different season. The card does not explain that two actions use different selection scopes.
- **Expected:** Make the distinction clear, particularly when the link is the heading for a specific season.
- **Cause:** `lib/ui/components/title_link.dart:42–49,85–89` (TitleLink.build); `lib/ui/shared/play_route.dart:28–52` (playOrPickUp); `lib/ui/pages/downloads/season_header.dart:31` (season title link); `lib/ui/pages/home/continue_shelf.dart:93–97` (ContinueWatchingShelf).
- **Confidence:** Confirmed by reading.
- **Fix direction (S):** Retain the season context in the preview or explicitly name the whole-series resume action.

### V15 — The episode preview omits watch-progress and current-playing context (annoying)

- **Steps:** Hover the episode name on a partly watched Continue watching item, then hover the current episode's name in the player's episode panel.
- **Happens:** The first card says Play episode even though the launch path resumes saved progress. The second offers Play episode although the surrounding row says Now playing and intentionally disables replay from that row. In-queue episode rows normally jump through the current queue, while the name preview launches a new episode request.
- **Expected:** Label Resume where appropriate and apply the queue/current-item action rules consistently.
- **Cause:** `lib/ui/components/cards/title_preview.dart:86–113` (EpisodePreview.build); `lib/ui/components/title_link.dart:79–83` (TitleLink.build); `lib/ui/pages/home/continue_shelf.dart:98–107,123–128` (ContinueWatchingShelf); `lib/ui/pages/player/episodes_panel.dart:237–265,291–295,307–346` (_episodeRow, _queueList); `lib/ui/shared/play_route.dart:55–65` (playEpisode, resume).
- **Confidence:** Confirmed by reading for the label and distinct action path. Check the exact effect of selecting the already playing episode via playback launch with a live source.
- **Fix direction (M):** Pass the originating row's playback action and presentation state into the episode preview instead of reconstructing a second command from title metadata alone.

### V16 — Preview synopsis and rating can be missing even after full details have loaded (annoying)

- **Steps:** Hover a title from a sparse catalog, saved list or person shelf whose summary does not include a plot or grade, but whose full details do. Wait for the backdrop and details to finish.
- **Happens:** The card updates the backdrop, length and certificate, but its synopsis, title, genres and rating stay sourced from the initial summary. There is no distinction between missing metadata, a failed lookup, and a successfully loaded title with no plot. Reopening the full title is the workaround.
- **Expected:** Fill missing summary fields from the fetched detail summary and show a compact failure/retry affordance when enrichment fails.
- **Cause:** `lib/ui/components/cards/title_preview.dart:35–49` (TitlePreview.build); `lib/ui/components/title_artwork.dart:72–88` (TitleBackdrop); `lib/imdb/models/details.dart:41–59` (ImdbTitleDetails.title). The request includes SentorrTitleSummary (lib/imdb/queries/details.dart).
- **Confidence:** Confirmed by reading.
- **Fix direction (S):** Use the resolved title fields with fallback to the original summary, keeping the original identity and immediate partial rendering.

### V17 — Some episode previews lose known season or date information (annoying)

- **Steps:** Compare an episode whose season number is missing in the episode record but known from the selected season on the title page, or compare an episode still on the series page with its saved Continue watching name preview.
- **Happens:** The title row's code and download request explicitly fall back to the selected season. The preview does not receive that fallback. Its badge and download item's season can therefore be incomplete. Continue watching, Downloads and the standalone player queue construct a synthetic ImdbEpisode with season and episode but no release date, so the preview also lacks the original air-date fact and cannot apply its future-date check.
- **Expected:** Preserve known episode context when constructing the preview and its actions.
- **Cause:** `lib/ui/pages/title/episode_list.dart:123–133,171–183` (EpisodeList._row); `lib/ui/components/cards/title_preview.dart:85–94,108–112` (EpisodePreview); `lib/player/models.dart:12–20` (PlaybackItem.episode); `lib/ui/pages/home/continue_shelf.dart:102–106`, `lib/ui/pages/downloads/row_frame.dart:152–163`, `lib/ui/pages/player/item_preview.dart:42–48` (synthetic episode construction).
- **Confidence:** Confirmed by reading for missing context; the actual incidence depends on IMDb metadata and saved-item origin. No claim that every such item is unplayable.
- **Fix direction (S):** Pass the effective season and existing episode context through, and distinguish unknown air date from a confirmed aired episode.

## Browsing, loading and changing content

### V18 — Hovering several uncached posters schedules full detail requests that survive dismissal (annoying)

> **Correction on review:** lowered from painful. The request lifetime is as described, but nobody has measured a slowdown.

- **Steps:** Browse an uncached Search or catalog row on a slow/mobile connection, pausing briefly on each of 10 different posters to compare them. Move off each before its artwork finishes.
- **Happens:** Each settled hover starts the full title-detail request, including up to 20 credits, recommendations and images plus episode and video summaries. Even after the card disappears, each request retains its provider until completion. It competes with the subsequent title lookup; the preview needs only a few fields and a backdrop. Cached and concurrent requests for the same ID are reused, so this applies especially to first-time browsing. No measured throughput claim is made.
- **Expected:** Speculative previews have a bounded cost and work abandoned by the viewer yields to the actively viewed title.
- **Cause:** `lib/ui/components/cards/title_preview.dart:35–40` (TitlePreview); `lib/ui/components/title_artwork.dart:72–74` (TitleBackdrop); `lib/imdb/providers.dart:9–29` (titleDetailsProvider.keepAlive); `lib/imdb/repository.dart:120–135` (getTitleDetails); `lib/imdb/queries/details.dart:10–34` (titleDetailsQuery). The keepAlive exists deliberately for queue callers that read .future and to warm title pages.
- **Confidence:** Confirmed by reading for request lifetime and payload; network impact requires measurement.
- **Fix direction (M):** Separate cancellable speculative demand from active detail/queue requests, or use a smaller preview request with shared caching and a bounded prefetch budget.

### V19 — A preview can change to another title underneath a stationary pointer (annoying)

> **Correction on review:** lowered from painful. The reuse is real but needs the list to change while a card is open, or during its short closing animation.

- **Steps:** In the Home Plan to watch shelf, open the first movie's hover card. While it is open, move that title out of Planned using its list menu, or have another device reorder/remove an earlier list entry.
- **Happens:** The shelf rebuilds an indexed list of same-type unkeyed tiles. A surviving slot's HoverPreview can be reused for a different title while the overlay remains open or during its closing animation. The new card's actions then belong to the replacement title. When the last tile disappears entirely, dispose clears _shown but does not send the Home preview-hidden notification, so Home can retain a stale scroll-preservation section.
- **Expected:** A preview has a stable media ID and closes if that media disappears. It never changes its target in place due to unrelated sync changes.
- **Cause:** `lib/ui/pages/home/list_shelf.dart:26–38,48–52` (ListShelf); `lib/ui/pages/home/async_shelf.dart:96–99` (AsyncShelf); `lib/ui/components/shelf.dart:118–139,176–190` (_tile); `lib/ui/components/hover_preview.dart:122–135,318–322` (didUpdateWidget, dispose, _overlay); `lib/ui/pages/home/home_page.dart:145–159` (_list). Reuse follows Flutter's Widget.canUpdate rule of matching runtimeType and key. The disposal path skips the notification sent by _remove.
- **Confidence:** Confirmed by reading for identity reuse and missing disposal notification. Verify pointer-over timing and resulting scroll correction when changing the last Planned item.
- **Fix direction (M):** Key preview ownership by media ID, close on identity change, and balance visibility notifications even when the tile is removed.

### V20 — Similar media tiles have different preview availability (annoying)

- **Steps:** Compare a movie's Continue watching artwork with an episode's artwork, or a Known for movie poster on a person page with the same movie in Filmography. Disconnect and compare the Downloaded home shelf with the regular home shelves. Hover artwork in Downloads or the player's episode panel, then hover its text name.
- **Happens:** Continue watching episode artwork has no preview, but the episode and show name links do. Offline Downloaded shelf tiles have neither preview nor name links. Filmography rows only navigate; Known for posters preview. Downloads and player rows preview through text links, while title-page episode rows preview through artwork. Users who learned the artwork or long-press gesture on one screen get inconsistent results.
- **Expected:** Use the same discoverable preview or equivalent action affordance for a given media item wherever its card is presented.
- **Cause:** `lib/ui/pages/home/continue_shelf.dart:90–143` (ContinueWatchingShelf); `lib/ui/pages/home/downloaded_shelf.dart:28–50` (DownloadedShelf); `lib/ui/pages/person/person_shelves.dart:40–54` (KnownForShelf), `lib/ui/pages/person/filmography_row.dart:48–86` (FilmographyRow); `lib/ui/pages/downloads/row_frame.dart:145–163` (_Details); `lib/ui/pages/player/episodes_panel.dart:253–295,307–347` (_episodeRow, _queueList); `lib/ui/pages/title/episode_list.dart:176–183` (EpisodeList).
- **Confidence:** Confirmed by reading.
- **Fix direction (M):** Standardize a preview affordance for comparable media tiles, applying the correct source row action and ensuring offline metadata works. Preserve intentionally plain player chrome links.

### V21 — An icon-only badge can be difficult to identify on a phone (polish)

- **Steps:** Browse a mobile poster shelf with titles on multiple lists. Try to identify their list status without opening each title, or hold the small list icon to read its tooltip.
- **Happens:** Poster badges always use the compact icon-only variant. Tooltip long press overlaps the tile's preview long press and has no permanent text. The full preview does display the correct list name, but requires another gesture.
- **Expected:** Status is identifiable through an obvious label or an accessible gesture that does not compete with opening the card.
- **Cause:** `lib/ui/components/cards/title_poster.dart:39–48` (titlePoster); `lib/ui/components/list_badge.dart:22–45` (ListBadge.build); `lib/ui/components/hover_preview.dart:354–365` (build). Flutter Tooltip uses a long-press recognizer by default on touch (material/tooltip.dart).
- **Confidence:** Confirmed by reading for the icon-only UI. Verify which recognizer wins when holding directly over a badge on Android.
- **Fix direction (S):** Make list status reliably available in the tile or a clearly identified action surface and avoid competing long presses.

### V22 — An Up next sheet can skip the episode it advertises (annoying)

> **Correction on review:** lowered from painful. The stale action is real, but only if the sheet is left open across an episode change on a touch tablet.

- **Steps:** On a touch tablet with the full player layout, long-press the still in the credits Up next card while episode 2 is next. Leave the sheet open until episode 2 starts automatically. Then press Play episode on the sheet still showing episode 2.
- **Happens:** The preview sheet holds the builder and the original PlaybackItem when opened. The keyed UpNextCard can be replaced without removing that separate route. Its Play callback advances the current queue, so if episode 3 is available, the advertised episode 2 is skipped. The download and details actions still identify episode 2.
- **Expected:** A preview command acts on the episode it shows, or the sheet closes when the upcoming item changes.
- **Cause:** `lib/ui/components/hover_preview.dart:347–352` (_showSheet); `lib/ui/components/preview_sheet.dart:17–35,49–57` (showPreviewSheet); `lib/ui/pages/player/up_next_card.dart:60–67` (UpNextCard); `lib/ui/pages/player/player_chrome.dart:255–265` (_UpNextSlot) keys the tile by next ID but passes actions.next; `lib/ui/pages/player/player_actions.dart:187` (next); `lib/player/session.dart:192–199` (PlayerSessionNotifier.next) advances relative to the current queue.
- **Confidence:** Confirmed by reading for stale action identity. Check that automatic advancement occurs underneath the modal sheet on real touch hardware.
- **Fix direction (M):** Bind the preview command to the intended item and validate it against the current queue, or close/update this modal when its media target changes.

### V23 — Previous and Next previews hide the destination from keyboard and remote users (annoying)

- **Steps:** In the full player, focus Next or Previous using a TV remote, Tab or a screen reader. Try identifying the episode you would select before activating the control.
- **Happens:** The separate read-only queue peek opens only on mouse entry. When an item exists it replaces the normal tooltip, but the accessible name of the button remains simply Next or Previous with the shortcut where applicable. A pointer viewer can identify the episode without opening the queue panel; other users must open the panel to establish the destination.
- **Expected:** The button includes the relevant destination in its accessible name and offers the same informational peek on intentional focus or long press.
- **Cause:** `lib/ui/pages/player/next_peek.dart:39–77,91–151` (QueueControl, _Peek); `lib/ui/components/player_control.dart:45–54,102` (PlayerControl).
- **Confidence:** Confirmed by reading. The already reported Previous restart mismatch (P20) is separate and excluded.
- **Fix direction (S):** Expose the known item name and code in the control label and provide a focus-accessible way to reveal the peek without accidentally activating transport.

### V24 — Next can keep showing a loading preview after it has stopped loading (annoying)

- **Steps:** Hover Next while the next season or queue item is resolving. Keep the pointer still until the lookup finishes with no next item or an error.
- **Happens:** The queue-control portal opened because loading was true. Its overlay always shows _LoadingPeek whenever item is null, including when the widget has updated to loading false. The button may now be disabled or offer another action, but the already visible peek continues to announce loading until the mouse leaves.
- **Expected:** The loading preview disappears or explains that the next episode could not be found as soon as resolution finishes.
- **Cause:** `lib/ui/pages/player/next_peek.dart:34–77,279–315` (_QueueControlState.build, _LoadingPeek) has no didUpdateWidget dismissal and no loading check inside overlayChildBuilder. The guard on the MouseRegion applies only when entering.
- **Confidence:** Confirmed by reading.
- **Fix direction (S):** Render a peek only while item exists or lookup is actually loading, and replace pending content with meaningful terminal state when lookup fails.

## Needs checking in the running app

- V1–V3: exercise mouse and touch menu opening, repeated checkboxes and confirmation after the preview has disappeared. Check that generic error reports are shown and that the persisted list changes match the confirmed command.
- V8: compare discrete wheel, high-resolution mouse wheel, horizontal trackpad movement, momentum and touchpad pinch/pan. Test wheel routing off a card, over a card and over its open menu.
- V11–V13: at all four edges, minimum desktop window height and 200% text, inspect whether action targets remain visible and reachable. Check whether a menu can overlap card actions, and whether a click during fade-out can hit a nearly transparent card.
- V19: verify when the source slot is recycled, including a paired update arriving while the list menu remains open, resizing, route changes, offline transition, and the final item leaving a shelf. Also verify the stale Up next sheet scenario in V22.
- Window blur/minimize and return with the pointer stationary over an open preview. AppActivity (lib/ui/shared/app_activity.dart:6–26) deliberately keeps tickers enabled for a visible inactive window and disables them on minimize or backgrounding. Check whether the native host synthesizes a mouse exit on blur. The shared HoverPreview closes when tickers are disabled. Check Escape, navigation by shortcuts while a menu is open, and stale menu counters.
- On a slow connection, press the pickup skeleton, leave and immediately launch another title. PickUpButton does not set loading or disable onPressed while pending (`pick_up_button.dart:26–30,50–60`); playOrPickUp awaits metadata before starting the launch, so command ordering and provider disposal deserve a delayed-response test. The already-known failed lookup is excluded from this report.
- Confirm whether partial-date future releases get treated as playable (ImdbDate.dateTime returns null without a full date); check with titles carrying only future year/month. Verify whether title backdrop failure with offline cached poster can fall back when metadata has a backdrop but the actual backdrop image is unavailable.
- Compare semantic tree in phone sheet and desktop, including long-press announcements, disabled controls and tooltip conflicts. Check with TalkBack, keyboard-only desktop and Android TV D-pad.
- Measure actual request count/bytes and contention for cold versus warm settled hovers (V18). Check reduced motion while a preview is already open, rather than only the preference at creation.

## Checked and fine

- Hover intent requires real mouse movement, 400 ms of settling within six logical pixels, and no intervening scroll/ancestor scroll activity. Entering via a moving scroll surface alone cannot open a new preview. Existing title_page_test.dart hover group explicitly covers these cases and ordinary open/leave.
- Moving from tile onto the preview has an 80 ms exit grace period, and pointer entry cancels dismissal. Desktop anchored menus have a retain counter; hover_preview_lifecycle_test.dart covers selecting an ordinary menu item while the card stays mounted. V1 concerns the later confirmation lifecycle.
- Preview geometry clamps width, height and placement to the window bounds on every layout. This handles ordinary left/right/top/bottom edges. V11 concerns contents clipped inside those bounds.
- Route ticker disable and preview becoming null trigger dismissal without mutating the portal during layout; hover_preview_lifecycle_test.dart explicitly covers those transitions. Dispose cancels both intent timers. The missing Home visibility balance is covered in V19.
- Pointer and touch normal tile taps remain independent of the long press path. TitleLink's own tap and keyboard activation route to the correct season/episode without playing the outer tile (title_link_test.dart).
- The touch frame has SafeArea and scrolling, and checks touch displacement to avoid treating a normal drag as a tap. A modal barrier and Back provide exit paths. The route-removal code targets the preview route specifically so a newly opened confirmation or download review need not be popped accidentally.
- A genuine future date disables playback and download on title-page episode rows and title links. V10 concerns the informational preview interaction; V17 concerns context omitted from synthetic records.
- ListBadge and ListButton watch the same watchStatusProvider, including paired merges through WatchListsNotifier.merge and _commit. No independent stale badge cache. Watch-list persistence is app-owned and survives closing the preview or restart. Existing known Completed behavior is excluded.
- Download lookup captures the root Navigator context and long-lived copies/review services before awaiting the local/cache/peer lookup (download_actions.dart:41–97). It reports caught errors and closes its lookup resources in finally. Preview dismissal by itself therefore need not break normal download preparation or peer-copy prompts. Playback launch similarly captures a notifier and creates an app-owned launch state; repeated starts cancel the previous launch.
- Missing artwork is handled with placeholders. TitleArtwork sizes network requests and decoding by cover layout and device pixel ratio. AppImage uses shared disk cache, checks cached alternate renditions, and retries image failures on online status changes. BlurredImage bounds its raster, discards stale render revisions and disposes images when superseded. No preview-specific resource leak established there.
- Initial hover reveal and dismissal honor reduceMotion, and AppImage removes fade durations when reduced motion is active. ArtworkFrame suppresses the zoom in that mode.
- Search, ordinary home catalog/top-rated/list shelves, Lists posters, title recommendations and person Known for all use the same title preview or equivalent PickUpPreview. Collection-specific tiles depend on the concurrent work and were excluded.
- The title link in player top chrome explicitly disables the preview. Its tap docks and browses the title; this is an intentional simple navigation target.
- New season Home previews name the season and pass the premiere episode to the same play command as the tile. New episode title links pass their episode destination and release check to the preview.
- Missing synopsis, genre and rating fields are omitted instead of displaying fabricated values. V16 covers the failure to enrich them with data that already arrived.
- Uncaught asynchronous failures use ErrorReports.install in lib/app/bootstrap.dart:131. Findings involving disposed refs describe a generic error rather than silent success.

## Deliberate behaviour worth reconsidering

- V4, V7: mouse-only overlay and touch long-press are intentional. The comments describe previews as supplementary and pointer-only; provide equivalent discovery and keyboard/remote access.
- V6: download menus are intentionally disabled in cards because of closing behavior. The bookmarks menu now has a hover retention mechanism, but touch ownership and management actions need the same attention.
- V9, V10: the card's whole surface deliberately acts like its originating tile, including episode playback and an inert upcoming episode. That creates inconsistent consequences for the same click and an apparently active no-op.
- V11: clipping the trailing synopsis in short windows is intentional. The layout does not guarantee that only the synopsis is clipped.
- V13: covering adjacent tiles without moving the shelf is intentional. Escape and stable action targets would retain that layout while helping users get out of the overlay.
- V18: warming the title page deliberately shares detail requests; separate speculative lifetime from the queue builder's need to await a retained request.
