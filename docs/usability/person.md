# Person page usability audit

## Summary

22 findings: **1 broken, 9 painful, 11 annoying, 1 polish**. All findings are based on source inspection. No app launch, browser inspection or new test execution. Existing tests and captured IMDb responses were read.

Five most worth fixing:

- **N1:** Make directors and writers reachable from a title.
- **N2:** Let viewers reach cast members beyond the first page of credits.
- **N6:** Retrieve the rest of a person's filmography and disclose incomplete counts.
- **N4:** Keep useful profile sections available when one IMDb field fails.
- **N8:** Show viewing/list/download state and provide the usual title actions in the filmography.

## Opening a person and loading their profile

### N1 — Directors and writers cannot be opened from their credits (painful)

> **Correction on review:** lowered from broken. The links were never built, rather than failing; the cast routes work.

- **Steps:** Open a movie by a director whose other work you want to watch. Select their name in the hero or look for them in the credits.
- **Happens:** The hero names are plain text. The cast shelf and wide series cast column only receive cast credits. A director, writer or producer who does not also appear in the returned cast has no route from the title to their profile. On a short window even the principal-credit text disappears.
- **Expected:** Each named person opens their profile, irrespective of their role or screen size.
- **Cause:** `lib/ui/pages/title/title_hero.dart:271,336,348` (`_people`, `_Credit`) discards the person identity and renders strings. `lib/ui/pages/title/title_page.dart:118` filters to `kind == 'Cast'`. `lib/ui/pages/title/title_shelves.dart:80` and `cast_column.dart:78` are the actual person entry points.
- **Confidence:** Confirmed by reading. The principal-credit query already returns IDs and portraits (`lib/imdb/queries/details.dart:19`).
- **Fix direction:** Preserve credit objects and expose focusable person links for principal and other crew credits. M.

### N2 — Cast members beyond the first credit page cannot be reached (painful)

> **Correction on review:** lowered from broken, for the same reason as N1. `getCredits` already supports paging but nothing calls it.

- **Steps:** Look for a supporting actor on a large ensemble title, including one listed after the first 20 IMDb credits.
- **Happens:** The cast is filtered from the first 20 credits. The shelf count is the number of cast entries in that preview. On wide series pages Show all expands just that preview. There is no next-page control or complete cast destination.
- **Expected:** Browse or expand the rest of the cast and open the desired person.
- **Cause:** `lib/imdb/providers.dart:22` (`titleDetailsProvider`) uses `previewLimit: 20`; `lib/ui/pages/title/title_page.dart:118` constructs cast from `d.credits.items`; `lib/ui/pages/title/cast_column.dart:29-55` and `title_shelves.dart:62-80` use only the supplied list. `lib/imdb/repository.dart:205` (`getCredits`) supports a cursor but has no UI caller.
- **Confidence:** Confirmed by reading. The query explicitly returns a next cursor (`lib/imdb/queries/details.dart:16`).
- **Fix direction:** Add a complete cast/crew browsing path using the existing paginated repository, with counts that distinguish loaded and total entries. M.

### N3 — An uncached offline profile looks like an empty profile (painful)

- **Steps:** Open a person from an already loaded title after losing internet access, with no cached person response.
- **Happens:** After the failed request the name remains, the loading state ends, and the known-for and filmography sections disappear. The disabled Biography and Filmography controls have no explanation. The local retry/error panel is specifically suppressed offline. Reconnection can recover automatically, but until then the person page looks like there is nothing to read.
- **Expected:** An explicit offline/unavailable profile state, preserving the known name and offering a clear way to retry when connected.
- **Cause:** `lib/ui/pages/person/person_page.dart:56-59,79-85,92-113` (`PersonPage.build`); `lib/shared/net/reconnect.dart:14-17,38-44` (`offlineAwareRetry`, `ReconnectReloader`) handles network recovery separately.
- **Confidence:** Confirmed by reading. Cached success and automatic reconnect are both supported, so this is specifically the uncached failure path.
- **Fix direction:** Render a useful offline empty state and appropriate connection recovery action. S.

### N4 — One failed field prevents reading the entire profile (painful)

- **Steps:** Open a person when IMDb provides basic details and credits but returns a GraphQL error for an ancillary field such as images or awards, or an unexpectedly shaped field in a credit.
- **Happens:** The entire profile fails, even when IMDb supplied the name, biography and other useful sections. The page reports a connection problem and disables its main actions. Retrying repeats the combined query.
- **Expected:** Display usable data and explain which sections failed, with a retry for those sections.
- **Cause:** `lib/imdb/queries/person.dart:17-41` combines all sections. `lib/imdb/client.dart:52-73` (`ImdbClient.query`) rejects any GraphQL errors, including partial data. `lib/imdb/repository.dart:29-38,272-283` (`_parse`, `getPerson`) rejects the entire mapped response on malformed fields. `lib/ui/pages/person/person_page.dart:92-99` supplies the generic connection message.
- **Confidence:** Confirmed by reading for these response conditions. The frequency of partial responses from live IMDb is unknown.
- **Fix direction:** Separate independently useful sections or recover valid partial data with explicit section errors. M.

### N5 — Retry can reuse the response that caused the profile failure (annoying)

- **Steps:** Open a person whose HTTP 200 response has a GraphQL data map without errors but a missing name or incompatible nested field. After the error, press Retry.
- **Happens:** The provider is invalidated but the repository uses the same cache policy. The response can pass the transport-level cache validity check even though mapping it later fails. An immediate retry can keep reading the same bad response until expiry or cache clearing.
- **Expected:** A user-triggered Retry requests a fresh response and gives a specific explanation if the profile is unavailable.
- **Cause:** `lib/ui/pages/person/person_page.dart:98` (`onRetry`), `lib/imdb/providers.dart:52-59` (`personDetailsProvider`), `lib/imdb/repository.dart:262-283` (`getPerson`, default `refresh = false`), `lib/imdb/client.dart:39-44`, `lib/shared/net/cache.dart:88` (`isGraphqlResult`), `lib/shared/net/cache_tiers.dart:33-52` (`cachedRequest`).
- **Confidence:** Confirmed by reading for a freshly cached response that passes validation and fails mapping. GraphQL error responses are excluded from the cache.
- **Fix direction:** Bypass the fresh cache on explicit retry and avoid retaining responses that fail person mapping. S.

## Finding and choosing work

### N6 — Show all misses credits after the first 250 records (broken)

- **Steps:** Open a prolific actor, director or writer with more than 250 credits across the queried roles. Switch roles, sort by rating and press Show all.
- **Happens:** IMDb is asked for only 250 credit records shared across six categories. The total is requested but discarded and no next cursor is requested. Unsupported titles and duplicate category records are removed afterwards, so even fewer may be displayed. The counts, chart, highest rated credit and sort all describe only that subset, and Show all promises a complete list of the subset. An entire role can disappear if no credit from that role arrives in the first page.
- **Expected:** Access to the remaining supported credits, with clear loaded/total information and sorting and career summaries identified as partial until complete.
- **Cause:** `lib/imdb/queries/person.dart:37` (`personDetailsQuery`); `lib/imdb/mappers.dart:174-177,197-213,260` (`_filmCredit`, `person`); `lib/ui/pages/person/filmography.dart:43-69,118-129` (`_FilmographyState.build`).
- **Confidence:** Confirmed by reading. The existing repository fixture exercises sorting and filtering, not pagination past this limit.
- **Fix direction:** Add cursor-based credit retrieval, preserve completeness and role counts, and expand incrementally. L.

### N7 — A person's filmography can disappear despite them having credits (painful)

- **Steps:** Visit a person who mostly works as a cinematographer, editor, composer or appears as themselves. Alternatively open a person with only game or podcast credits.
- **Happens:** Their role is excluded at the query, or their titles are filtered after retrieval. Even if the opening title supplies proof of their work, the profile can have no filmography section and a disabled Filmography button. This is a deliberate limited audiovisual selection, but the UI gives no indication of the limitation.
- **Expected:** Explain which work the app displays and when none of the person's credits qualify; make the available external profile useful in this case.
- **Cause:** `lib/imdb/queries/person.dart:3-13` (`personCreditCategories`); `lib/imdb/models/title.dart:3-15,41` (`imdbWatchableTypeIds`, `isWatchable`); `lib/imdb/mappers.dart:174-177,245-249`; `lib/ui/pages/person/person_page.dart:79,105-113`.
- **Confidence:** Confirmed by reading. Excluding games/podcasts and lesser roles is intentional; the unexplained empty result is the issue.
- **Fix direction:** Explain supported categories and empty results; consider an explicit additional-roles view for supported titles. M.

### N8 — Filmography rows conceal viewing status and require a title visit for every action (painful)

- **Steps:** Browse an actor's work to find movies you have not watched, add several to a list, or find one already downloaded on this or a paired device. Compare a title in Known for with its row in Filmography.
- **Happens:** Every filmography row only shows year, poster, title, role, kind and IMDb rating. It has one action, open title. The same title in Known for has a reactive list badge, play and hover preview with list/download controls. There is no equivalent glanceable status or action in the full credits list. Even when offline or when paired availability changes, the rows give no indication of usable media.
- **Expected:** Recognize saved/watched and available work and use ordinary title actions directly while browsing a long list.
- **Cause:** `lib/ui/pages/person/filmography_row.dart:16-26,48-142` (`FilmographyRow`); `lib/ui/pages/person/person_shelves.dart:45-54` (`KnownForShelf`); `lib/ui/components/cards/title_poster.dart:35-51` (`titlePoster`); `lib/ui/components/cards/title_preview.dart:44-60` (`TitlePreview`); `lib/ui/components/list_badge.dart:22-25` (`ListBadge`).
- **Confidence:** Confirmed by reading. This concerns missing status and per-row actions, independent of collection/group-download edits and the already known navigation-state problem.
- **Fix direction:** Reuse existing list and per-title download/playback status and actions in a compact row treatment that works with remote focus. M.

### N9 — Large filmographies require crossing the entire list between filters (painful)

- **Steps:** Show all on a person with 150+ supported acting credits, browse well down the list and decide to inspect their directing credits or change sort order.
- **Happens:** Role/sort controls are at the top of the filmography only. Show fewer is at the far end of the expanded list. There is no incremental load, text lookup or year jump within the list. The entire expanded set is mounted inside the page scroll view, and collapse can shrink the scroll range drastically. A remote user must traverse many individual rows to get back to the controls.
- **Expected:** Reach filters and jump within long careers without traversing the entire list, and expand or collapse without losing the working area.
- **Cause:** `lib/ui/pages/person/filmography.dart:34-37,61,73-129` (`_FilmographyState`); `lib/ui/pages/person/person_page.dart:125-142` (`SingleChildScrollView`, full column construction).
- **Confidence:** Confirmed by reading for control placement and full construction. Actual jank and focus after collapse need a run; no performance measurements claimed.
- **Fix direction:** Introduce incremental/lazy browsing and reachable filter controls, with collapse returning to a sensible visible row. M.

### N10 — Series credits do not let you find the episodes the person appeared in (painful)

- **Steps:** Select a guest actor from a long-running series. In their credits find a row that says they appeared in one or a few episodes and open it to watch their performance.
- **Happens:** The row shows a count and possibly years, but opens the series without an episode or season hint. It is left to the viewer to find the relevant episodes among potentially hundreds. The chart does the same.
- **Expected:** Reach the actor's credited episodes or at least a list of the relevant seasons and episode titles.
- **Cause:** `lib/imdb/queries/person.dart:39-40` (`episodeCredits(first: 0)` fetches only count and range); `lib/imdb/models/person.dart:25-34`; `lib/ui/pages/person/filmography_row.dart:39-46`; `filmography.dart:115`; `lib/ui/pages/person/person_page.dart:111` uses `ref.openTitle` without season/episode arguments.
- **Confidence:** Confirmed by reading. Series-wide navigation and count are deliberate, but the guest-credit browsing dead end remains.
- **Fix direction:** Fetch episode credits on demand and offer a jump to the relevant episodes. M.

### N11 — Grouping multiple roles can drop parts of the credited work (annoying)

- **Steps:** Inspect a title with two entries for the same person in one role group (for example writer and creator, or actor and actress records), with differing characters, jobs or episode metadata.
- **Happens:** The rows merge into one. Jobs are unioned, but characters always come from the first record and episode count/range come from whichever record first has a non-null value. A second character or distinct period can vanish; the row's year and position then reflect the retained metadata. The existing writer/creator test checks only one merged job label.
- **Expected:** One compact entry retaining all distinct roles, with honest episode metadata where overlaps cannot be resolved.
- **Cause:** `lib/ui/pages/person/person_format.dart:18-38` (`CreditGroup.of`) and `:43-48` (`roleLabel`); `lib/imdb/models/person.dart:34` (`year`).
- **Confidence:** Confirmed by reading for duplicate same-group records. Frequency of differing character/episode metadata in live responses is unknown.
- **Fix direction:** Merge character sets and represent distinct episode ranges without double counting overlapping episode credits. S.

### N12 — Unreleased titles can look ready to watch (annoying)

- **Steps:** Find an announced movie in a profile's latest credits or a future title among Known for; try to decide whether it is available.
- **Happens:** Dated future work sorts alongside released work, and an undated row displays TBA without distinguishing missing date from unreleased status. Known-for cards receive an ordinary Play callback based purely on membership in the watchable type set. The credit summary does not fetch release date or production status, so the page cannot reliably communicate release availability.
- **Expected:** Distinguish upcoming, uncertain and released work before opening a torrent search.
- **Cause:** `lib/imdb/queries/summary.dart:2-10` (`titleSummaryFragment`); `lib/imdb/mappers.dart:204-213` (`person`); `lib/ui/pages/person/filmography_row.dart:72`; `lib/ui/pages/person/person_shelves.dart:45-54` (`KnownForShelf`); `lib/imdb/models/title.dart:41`.
- **Confidence:** Confirmed by reading for the displayed date/status and enabled callback. Whether a particular unreleased title is obtainable from torrents is unknown.
- **Fix direction:** Carry release status/date into credit presentation and make upcoming actions explicit. M.

### N21 — Individual episode credits open through the movie playback path (annoying)

> **Correction on review:** lowered from painful. The code path is real, but IMDb normally credits people on the series rather than on single episodes, and no captured response here shows a `tvEpisode` credit. Confirm it happens before fixing.

- **Steps:** Open a filmography that includes a title whose IMDb type is `tvEpisode`, select it, and attempt to play it as a guest performance.
- **Happens:** The episode is allowed in the credit list, but the title summary lacks parent series and episode number. Opening it creates a plain title route. Playing a non-series title creates a standalone movie-style playback item and recommendations queue, so the series identity and episode numbering used by normal episode playback are absent. Even if a torrent matches by episode name, the viewer loses series context and consecutive-episode behavior.
- **Expected:** Resolve a standalone episode credit to its series and exact episode and use the normal episode entry point.
- **Cause:** `lib/imdb/models/title.dart:3-15` (`imdbWatchableTypeIds`); `lib/imdb/queries/summary.dart:2-10` (`titleSummaryFragment`); `lib/ui/pages/person/filmography.dart:115`, `person_page.dart:111`; `lib/ui/shared/play_route.dart:15-17`; `lib/player/queue_builder.dart:65-76` (`QueueBuilder.immediate`); `lib/player/models.dart:25-30` (`PlaybackItem.isEpisode`).
- **Confidence:** Confirmed by reading for a standalone episode returned by IMDb with `canHaveEpisodes` false. Actual torrent lookup success depends on the release. This finding concerns episode identity, independent of collection queue changes.
- **Fix direction:** Fetch parent and numbering information for episode credits and open the canonical episode route. M.

### N22 — The initial filmography can hide a person's main profession (annoying)

- **Steps:** Open a director or writer who also made a cameo in one film, or someone with credits in only a single group.
- **Happens:** The default always selects Acting if any acting credits exist, regardless of the person's primary work or the credit that led here. If only one group exists, its chip is omitted, and the section heading says only Filmography. A generic job is removed from the row label, so the user may need to infer the role from the hero even when they came to browse one specific profession.
- **Expected:** Default to the relevant or principal role when it is known and identify the currently displayed profession even in a one-group profile.
- **Cause:** `lib/ui/pages/person/filmography.dart:48-56,65-82` (`_FilmographyState.build`); `lib/ui/pages/person/person_format.dart:43-48` (`roleLabel`); `lib/ui/shared/title_route.dart:22-27` (`PersonRoute` carries only the person).
- **Confidence:** Confirmed by reading. Acting-first ordering is explicitly deliberate; the role-selection friction is most noticeable for a primarily non-acting person.
- **Fix direction:** Carry originating role context when available and use primary profession or largest group as fallback; label the selected role consistently. S.

## Career strip

### N13 — Touch users cannot identify a dot before opening it (annoying)

- **Steps:** On a phone, examine the chart for an especially busy year. Tap a dot or drag across it to see which title is represented.
- **Happens:** Hover alone changes the readout. Tapping immediately opens the nearest hit title; dragging does not scrub or select dots. Dense years are especially difficult: the stack occupies 88 logical pixels regardless of credit count, with a minimum radius of 1.5 and potentially overlapping dots. No zoom or alternate selection is available. Keyboard/remote users can use rows, but the chart itself is deliberately pointer-only.
- **Expected:** Preview the selected work before navigating, with sufficiently distinct targets or year selection for crowded careers.
- **Cause:** `lib/ui/pages/person/career_strip.dart:9-13,38-87,102-120,159-183` (`CareerStrip`, `_hit`, `_layout`).
- **Confidence:** Confirmed by reading for the gesture contract and geometry; verify target selection on physical touch screens.
- **Fix direction:** Touch selection and a separate open action, plus an accessible year-based alternative for crowded plots. M.

### N14 — The chart reports undated work as if it were plotted inside the career span (annoying)

- **Steps:** Browse someone with several dated credits and a number of TBA credits. Compare the career summary and plotted dots.
- **Happens:** The span and dots exclude undated credits, yet the summary and semantic label count the entire group. An undated work can even be named highest rated if it has a rating. For a person with only undated work there is no chart at all. Several-year series credits are represented by a single dot in their first work year, so the plot does not indicate continuing work.
- **Expected:** Count plotted credits accurately, indicate undated work separately, and explain that series dots represent the start of credit periods.
- **Cause:** `lib/ui/pages/person/person_format.dart:115-120` (`careerSpan`); `lib/ui/pages/person/career_strip.dart:32-44,84-93,124-131,153-158` (`build`, `_peak`, `_layout`); `lib/imdb/models/person.dart:34`.
- **Confidence:** Confirmed by reading.
- **Fix direction:** Make chart summaries refer to the plotted subset and disclose date/range conventions. S.

### N15 — Brightness and highest-rated labels use unexplained different rules (polish)

- **Steps:** Compare bright dots with the named highest-rated work, then switch Top rated first.
- **Happens:** A 10-rated title with 20 votes receives full chart brightness and sorts first but cannot be the highest-rated summary selection. The summary applies a 1,000-vote threshold without labeling it. A dot with no rating is hollow, and the page has no visible explanation of the encoding.
- **Expected:** Clear rating legend and a summary explaining the minimum votes, so the different ranking outcomes make sense.
- **Cause:** `lib/ui/pages/person/career_strip.dart:90-93,124-131,205-231` (`_peak`, `_strength`, `_StripPainter.paint`); `lib/ui/pages/person/filmography.dart:58-60`.
- **Confidence:** Confirmed by reading. Minimum votes for the peak is deliberate.
- **Fix direction:** Explain the encoding and qualifier on the peak label. S.

## Biography, pictures and trivia

### N16 — The biography reader has no remote-focusable reading region (painful)

- **Steps:** On Android TV, open Biography for someone with an extensive biography. Use Down/Up to read past the first viewport.
- **Happens:** The sheet contains only static text inside a scroll view and an interactive Close button outside it. There is no focusable reader or scroll controller action for remote navigation. Flutter's directional focus has no text target in the scroll view; the sheet may leave focus on Close. A mouse wheel and touch scrolling are available, but the TV user may be unable to scroll the text. Desktop keyboard-only navigation has the same risk.
- **Expected:** Up/Down or paging reads the scrollable biography with visible focus and a reliable way to reach Close.
- **Cause:** `lib/ui/pages/person/biography_sheet.dart:35-73` (`_BiographySheet.build`); `lib/ui/components/adaptive_sheet.dart:54-72` (`showAdaptiveSheet`); Flutter SDK `widgets/scrollable_helpers.dart:410-420,461-497` (`ScrollAction`) requires a scrollable ancestor of the action context or an attached primary controller. `Scrollable` itself does not supply a focus target; `lib/ui/components/dialog_scroll.dart` only adjusts scrollbar geometry.
- **Confidence:** Needs a run in the app. Check actual Android TV focus on opening, whether Up/Down or Page Down scrolls with Close focused, and whether desktop Tab can reach the reader. Mobile may inherit a primary controller, so absence of a focusable reader alone does not prove all keyboard scrolling fails.
- **Fix direction:** Give the reading region an explicit focus/scroll contract with remote/key actions and accessible Close navigation. M.

### N17 — Photos count advertises more images than can be seen (annoying)

- **Steps:** Open a celebrity with hundreds of photos. Browse the Photos shelf to its end or try opening one image for a closer look.
- **Happens:** The header uses the total from IMDb, but the shelf contains only the first 20 images. It has no load-more or open-photo action. Each photo is a cropped fixed-aspect-ratio image; alternate parts of a tall or wide picture cannot be inspected. On remote, these are passive artwork without focus targets, and the shelf's paging arrows are pointer-only.
- **Expected:** Clearly identify the preview size, allow the advertised remaining images to be viewed, and provide a way to inspect a photo using the available input.
- **Cause:** `lib/imdb/repository.dart:262-275` (`getPerson` default photoLimit); `lib/imdb/models/person.dart:110-111`; `lib/imdb/mappers.dart:238,261`; `lib/ui/pages/person/person_shelves.dart:77-97` (`PhotosShelf`); `lib/ui/components/shelf.dart:192-209,221-246` (`_EdgeArrow`).
- **Confidence:** Confirmed by reading for the count and missing controls. Verify whether TV-specific system scrolling can reach farther images despite the absence of focusable photo tiles.
- **Fix direction:** Label the preview, add cursor-backed photo viewing and focusable image navigation. M.

### N18 — The phone profile never displays the person's headshot (annoying)

- **Steps:** Open a cast member on a narrow phone, particularly a little-known actor with a portrait but no known-for poster artwork. Look at the top of the page before and after loading.
- **Happens:** The route already includes their photo, but compact and short layouts omit the portrait entirely. The upper band instead displays a poster wall from their work, empty before details arrive and potentially empty after. The user cannot see the person's face in the hero despite a valid image, and a compact profile has no other dedicated headshot display.
- **Expected:** Preserve the identifying portrait in a compact form, including during loading.
- **Cause:** `lib/ui/pages/person/person_hero.dart:56-58,64,97-105,124-138` (`PersonHero.build`, `_wall`); `lib/ui/components/hero_frame.dart:47-64,89-112` (`HeroFrame`); `lib/ui/shared/title_route.dart:22-27` (`PersonRoute`).
- **Confidence:** Confirmed by reading. Portrait omission is deliberate responsive behavior.
- **Fix direction:** Keep a small portrait in compact layouts and use it as an appropriate fallback when the poster wall is empty. S.

### N19 — Trivia and quotes stop without saying they are samples (annoying)

- **Steps:** Read the trivia and quotations for a person with extensive IMDb entries, possibly after expanding a large filmography.
- **Happens:** The sections display at most six trivia items and four quotes under unqualified headings. There is no total, more content action or indication of sampling. On a remote the static notes are also after the filmography and photos without their own focusable navigation target.
- **Expected:** Indicate that the notes are a preview and offer a way to reach more, including keyboard/remote access to the section.
- **Cause:** `lib/imdb/queries/person.dart:35-36`; `lib/imdb/mappers.dart:167-172,262-263`; `lib/ui/pages/person/person_trivia.dart:21-49,72-115` (`PersonTrivia`, `_Notes`); `lib/ui/pages/person/person_page.dart:120-123`.
- **Confidence:** Confirmed by reading for the sampling and lack of more controls. Remote scroll access needs checking.
- **Fix direction:** Label the samples and provide focusable navigation to additional entries or their corresponding external section. S.

### N20 — Open on IMDb has no useful recovery when the external handler fails (annoying)

- **Steps:** On a TV with no browser installed, or desktop with a broken default URL handler, press Open on IMDb.
- **Happens:** The code discards the returned boolean. On platforms that return false, the action produces no feedback. On Android the installed URL launcher throws `ACTIVITY_NOT_FOUND` when no handler exists, so Sentorr's generic unexpected-error toast can appear. The viewer cannot copy the URL from this control or understand the handler requirement from its error.
- **Expected:** A specific message and usable copy-link fallback when opening fails.
- **Cause:** `lib/ui/pages/person/person_page.dart:86-89` (`onImdb`); installed `url_launcher` 6.3.3 `lib/src/url_launcher_uri.dart:38-39`; `url_launcher_android` 6.3.33 `lib/url_launcher_android.dart:112-129`; `lib/app/bootstrap.dart:131` (`ErrorReports.install`).
- **Confidence:** Confirmed by reading. Actual external handlers vary by device and platform.
- **Fix direction:** Handle false and exceptions with user-facing feedback and offer to copy the profile link. S.

## Needs checking in the running app

- N16: Real remote focus when the biography opens; scrolling on a long biography, including short-height windows. Test desktop keyboard separately, including Tab, Page Down and Escape. Check whether scrolling is inherited through the primary controller on Android.
- N13: Touch accuracy for sparse and crowded careers, tap versus vertical drag, and moving the mouse between role filters while a dot is highlighted. Check whether the old hover readout persists after a role switch or resize. The chart retains `_hovered` across widget updates, but pointer exit and hover dispatch can clear it.
- N17/N19: Reach the full horizontal photo preview and the bottom of passive trivia and quotes with D-pad alone; check whether system scroll actions provide an alternative.
- N9: Expand a 200-row list, scroll to the bottom and collapse while keyboard or remote focus is on Show fewer. Check focus, scroll offset and response time. Test a sort change with the caret/focus on a row after expansion.
- Narrow phone with large text, a long title and several character names: verify readability of the fixed year/rating columns (`filmography_row.dart:69-139`), the one-line role and kind labels, Biography facts with fixed 112-wide label column (`biography_sheet.dart:131-153`), and the split hero actions. The details page remains scrollable, but exact clipping depends on fonts and constraints.
- Verify a long person/title/person chain and rapid repeated Back/activation during route transitions. `app_shell.dart:205-223` keeps outgoing children in an animated stack briefly. The existing Back/scroll loss is already documented elsewhere and excluded here.
- Test partial responses and cached profiles across actual offline/reconnect and app restart, including a cached profile followed by an uncached title. The code supports cached success and reconnect invalidation; it is unclear how frequently partial IMDb responses occur in practice.
- Adult and unusual content: the summary query has no adult classification, and the allowlist includes short, video, musicVideo and tvEpisode while excluding game and podcast types. Verify what IMDb actually returns for the filtered credits and whether the playback flow can resolve these unusual titles. There is no confirmed adult-content setting or policy in this path, so no separate policy violation is asserted.

## Checked and fine

- Actor entry points from both regular cast shelves and the wide series cast column open the correct immutable person ID. Repeated opening of the same top-most person is coalesced by `OpenRoutesNotifier.openPerson` (`title_route.dart:50-55`). The existing widget test covers actor entry and return to title, and another covers role switching and opening a title.
- Loading begins with the known name and (where layout permits) portrait. Skeletons cover biography, Known for and filmography. Main actions are disabled until their data arrives; Back and the external link remain available. Leaving disposes the person provider and cancels its request when no longer listened to.
- Offline profiles already present in the HTTP cache can load through the cache policy. The shared reconnect observer retries failed network providers and images rebuild when online state changes. The page does not need to manually implement a second reconnect timer.
- A missing image on medium/wide uses an explicit person placeholder. Missing optional scalar facts are generally omitted. Partial year dates avoid fabricated ages. The biography sheet can open for personal facts even without biography text; its scrollable body is bounded and the close control remains separate.
- Filmography ordering uses the person's own episode start year if present, otherwise the title release year. Undated credits sort last in the default chronological order. The mapper uses original order as a tie-breaker. Existing `repository_test.dart:280` covers facts and dated credits; `person_page_test.dart` covers life labels and writer/creator grouping.
- Filmography role chips and rows use the shared `Interactive` keyboard/TV activation and focus treatment, including Enter, Space and Select plus automatic scrolling to focused remote controls. The one-role case still has a sort toggle. Chart all-undated input safely returns an empty chart.
- Known-for uses the normal title poster and pickup preview, with list status and title-level actions; no alternative playback implementation is introduced. The known pickup-error behavior and collection/group-download WIP were excluded.
- Trivia and quotes render complete returned text without a line cap. Wide layouts use separate columns and narrow layouts stack them. There are no destructive person-page actions or stored person-specific preference mutations to undo.

## Deliberate behaviour worth reconsidering

- N7: `queries/person.dart` explicitly omits self, archive footage, thanks and soundtrack credits to keep talk-show appearances from burying the work. Preserve a curated default while explaining omissions and allowing supported crew work to be reached.
- N9: The page explicitly builds sections eagerly so the hero's Filmography jump can find its target. This trades away incremental list browsing for a convenient section jump.
- N13: The strip is explicitly described as a pointer convenience, with the rows as its accessible path. This is reasonable for keyboard navigation, but touch users can open an unknown dot accidentally and dense charts are difficult to use.
- N14/N15: The plot uses first-credit years and a 1,000-vote cutoff for naming a peak. These are understandable chart choices when stated in the UI.
- N18: Short layouts intentionally conserve vertical space, and compact layouts omit the portrait. Identity can still be preserved in a smaller image.
- N17/N19: Photos and notes are previews by query design. The page should communicate that scope when users reach their ends.
