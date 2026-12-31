# Search usability audit

## Summary

| Severity | Count |
| --- | ---: |
| Broken | 1 |
| Painful | 7 |
| Annoying | 16 |
| Polish | 5 |
| Total | 29 |

The five most worth fixing are Q1 (common spellings such as "wall-e" find nothing), Q2 (an exact title is buried under popular ones), Q4 (people cannot be found), Q6 (a new search can open partway down its results) and Q7 (arrow keys cannot leave the search field).

Source audit, with IMDb's live answers checked directly on 2026-12-30 for the queries named below, and widget tests written against the unfixed code where noted. The app was not run. Findings already in the other reports are left out: preview access from the keyboard (V4), hidden long press (V7), stale Home rows (H1), narrowing a saved list (L16).

## Finding things

### Q1 — Common spellings of popular titles find nothing (broken)

- **Steps:** Search for `wall-e`, `intersteller`, `brooklyn 99`, `lotr`, `千と千尋` or `아저씨`. Search for `spiderman`.
- **Happens:** All but the last say "No titles found". `spiderman` lists ten fan films and none of the Spider-Man movies.
- **Expected:** The obvious title, as IMDb's own search box gives.
- **Cause:** `lib/search/notifier.dart:87-96` (`_fetch`) only asks IMDb's advanced title search, which matches whole words of the title. `lib/imdb/repository.dart:286` (`suggestTitles`) calls the service that does forgive spelling and knows native titles, but nothing in the app uses it.
- **Confidence:** Confirmed against live IMDb.
- **Fix direction:** Lead the results with IMDb's suggestions for the typed name. M.

### Q2 — The title you typed is buried under more popular ones (painful)

- **Steps:** Search for `it`, `us`, `up` or `x`.
- **Happens:** Results are every title containing the word, by popularity. `it` has 5,945 and the film It is not among the first six; Up is fourth, X is sixth.
- **Expected:** An exact title first.
- **Cause:** `lib/search/models.dart:92` defaults to popularity order and IMDb's advanced search has no relevance order (asking for one is rejected).
- **Confidence:** Confirmed against live IMDb.
- **Fix direction:** As Q1. M.

### Q3 — Adding the year or the season finds nothing (painful)

- **Steps:** Search for `dune 2021`, `matrix 1999`, `the bear season 2` or `breaking bad s01e02`.
- **Happens:** `dune 2021` finds one parody; the others find nothing.
- **Expected:** The movie from that year; the series.
- **Cause:** `lib/search/models.dart:129-146` (`toFilters`) sends the text as typed and every word must be in the title.
- **Confidence:** Confirmed against live IMDb.
- **Fix direction:** Suggestions understand years; drop a trailing season or episode number. S.

### Q4 — People cannot be found (painful)

- **Steps:** Search for `christopher nolan` or `zendaya`.
- **Happens:** Documentaries with the name in their title. Person pages exist but are only reachable from a title's credits.
- **Expected:** The person, opening their page.
- **Cause:** `lib/ui/pages/search/search_results.dart:41-118` shows titles only; `lib/imdb/repository.dart:307` drops people from suggestions.
- **Confidence:** Confirmed by reading.
- **Fix direction:** Show matching people above the titles. M.

### Q5 — TV movies, specials and shorts are left out without saying so (painful)

- **Steps:** Search for `sherlock the abominable bride` or Pixar's `piper`.
- **Happens:** The first finds nothing and the second does not list the short. The hint is to try another spelling. Only choosing the right Type under Filters finds them.
- **Expected:** A name search covers everything Sentorr can play.
- **Cause:** `lib/search/models.dart:134-136` limits an unset Type to movies and series, which suits browsing but not a typed name.
- **Confidence:** Confirmed against live IMDb.
- **Fix direction:** Limit types only while browsing. S.

### Q14 — A pasted IMDb link or ID finds nothing (annoying)

- **Steps:** Paste `https://www.imdb.com/title/tt0816692/` or `tt0816692`.
- **Happens:** "No titles found".
- **Expected:** That title; for an episode, its series; for a person, the person.
- **Cause:** `lib/search/models.dart:129` treats it as words of a title.
- **Confidence:** Confirmed against live IMDb.
- **Fix direction:** Recognise the ID. S.

### Q23 — Episodes cannot be found by name (annoying)

- **Steps:** Search for `ozymandias`.
- **Happens:** Unrelated titles; no sign that episodes are not searched.
- **Expected:** The Breaking Bad episode, or a hint.
- **Cause:** `lib/imdb/models/search.dart:72` excludes `tvEpisode`, and results only know how to open a title.
- **Confidence:** Confirmed by reading.
- **Fix direction:** A separate episode result naming its series, opening it at the episode. M to L.

## Typing and results

### Q6 — A new search can open partway down its results (painful)

- **Steps:** On a phone, scroll far down, scroll up a little so the field floats back, and search for something else. Or open a genre from a title page after scrolling Search.
- **Happens:** The page keeps its old offset within the shorter new list, so the best matches are above the screen and more pages load at once.
- **Expected:** New results start at the top.
- **Cause:** `lib/ui/pages/search/search_page.dart:85-90` listens to results but never resets `_scroll`.
- **Confidence:** Confirmed by a widget test.
- **Fix direction:** Return to the top whenever a new search starts. S.

### Q15 — Every pause while typing blanks the results (annoying)

- **Steps:** Type a title slowly. Also type a letter and delete it again after scrolling through several pages.
- **Happens:** Each pause swaps all posters for skeletons, then plays the entrance again. Returning to the same text searches again and drops the loaded pages.
- **Expected:** The previous results stay until new ones arrive; the same text changes nothing.
- **Cause:** `lib/search/notifier.dart:75-86` (`_fetch`) clears the items at the start of a search; `:44-53` (`setTerm`) compares with the previous keystroke, not with what is shown.
- **Confidence:** Confirmed by reading.
- **Fix direction:** Keep and dim the old results; skip a search that is already answered. S.

### Q24 — Enter does not search at once (polish)

- **Steps:** Type a title and press Enter.
- **Happens:** The search still waits out the typing pause.
- **Expected:** Enter searches now.
- **Cause:** `lib/ui/pages/search/search_page.dart:166-181` has no `onSubmitted`.
- **Confidence:** Confirmed by reading.
- **Fix direction:** Submit at once. S.

### Q16 — A failed search stays failed after the connection returns (annoying)

- **Steps:** Search offline, reconnect. Or leave Search and come back.
- **Happens:** The error stays until Try again is pressed, while Home reloads by itself.
- **Expected:** It searches again once online.
- **Cause:** `lib/search/notifier.dart` holds the error in plain state, which `lib/shared/net/reconnect.dart` cannot reload, and nothing listens to `onlineProvider`.
- **Confidence:** Confirmed by reading.
- **Fix direction:** Retry on reconnecting and on returning to the page. S.

### Q25 — A failed search says 0 titles (polish)

- **Steps:** Search offline.
- **Happens:** "0 titles" above "Couldn't search. Check your connection."
- **Expected:** No count.
- **Cause:** `lib/ui/pages/search/search_toolbar.dart:23,29-61` ignores the error.
- **Confidence:** Confirmed by a widget test.
- **Fix direction:** Say the search failed. S.

### Q26 — Popular titles can be days old (polish)

- **Steps:** Leave the app in the tray for days, then open Search.
- **Happens:** The same list as when it was first opened.
- **Expected:** A current list.
- **Cause:** `lib/search/notifier.dart:33-41` searches once per app run; pages stay alive.
- **Confidence:** Confirmed by reading.
- **Fix direction:** Search again on returning after an hour, if still at the top. S.

### Q22 — Results do not show what is downloaded (annoying)

- **Steps:** Search for a movie you have downloaded.
- **Happens:** The poster shows its list, live, but not that it is on this device. The preview does.
- **Expected:** A small mark, as lists have.
- **Cause:** `lib/ui/components/cards/title_poster.dart:44` stamps only the list.
- **Confidence:** Confirmed by reading.
- **Fix direction:** Add it to the shared poster, so every page gains it. S to M.

## Keyboard, remote and focus

### Q7 — Arrow keys cannot leave the search field (painful)

- **Steps:** On a TV, close the on-screen keyboard with Back while the field has focus, then press Down. On desktop, press Down after typing.
- **Happens:** Nothing. On a TV the only ways out are reopening the keyboard and submitting, or Back, which leaves Search.
- **Expected:** Down goes to the results.
- **Cause:** `lib/ui/pages/search/search_page.dart:166` uses a plain field; Flutter's `default_text_editing_shortcuts.dart:205` takes Down as a caret movement.
- **Confidence:** Confirmed by a widget test.
- **Fix direction:** Move focus down from the field. S.

### Q8 — Back from a result loses your place for keyboard and remote (painful)

- **Steps:** Move to a poster with arrows or Tab, open it, go Back, press an arrow.
- **Happens:** The scroll position is kept but focus is not, so navigation starts over from elsewhere on the page.
- **Expected:** The opened poster has focus.
- **Cause:** `lib/ui/components/app_shell.dart:104-113` excludes the page beneath from focus and never gives it back.
- **Confidence:** Confirmed by a widget test. Every destination shares it.
- **Fix direction:** Remember and restore focus in the shell. S.

### Q9 — The field is not focused the first time Search opens (annoying)

- **Steps:** On desktop, start the app, open Search and type.
- **Happens:** Nothing is typed. From the second visit on it works.
- **Expected:** Ready to type every time.
- **Cause:** `lib/ui/pages/search/search_page.dart:70-80` focuses when the destination changes, but `lib/ui/components/page_stack.dart` only builds the page after that change.
- **Confidence:** Confirmed by a widget test.
- **Fix direction:** Focus on first build too. S.

### Q10 — Coming back and typing adds to the old search (annoying)

- **Steps:** On desktop, search for `dune`, visit Home, return and type `alien`.
- **Happens:** The field takes focus with the old text unselected, giving `dunealien`.
- **Expected:** The old search stays visible but typing replaces it.
- **Cause:** `lib/ui/pages/search/search_page.dart:74-79` only requests focus.
- **Confidence:** Likely; whether the platform selects text itself needs the app.
- **Fix direction:** Select the text. S.

### Q13 — There is no quick way back to the field (annoying)

- **Steps:** From anywhere on desktop press Ctrl/Cmd+F or Ctrl/Cmd+K. While deep in results, press Search in the navigation again.
- **Happens:** Nothing.
- **Expected:** Search opens with the field ready.
- **Cause:** `lib/ui/components/back_gesture.dart:129-137` is the shell's only set of shortcuts; `lib/ui/components/app_shell.dart:44-47` (`go`) is silent when the page is already shown.
- **Confidence:** Confirmed by reading.
- **Fix direction:** Add the shortcuts and handle the repeat. S.

### Q29 — The Filters button does not say whether it is open (polish)

- **Steps:** Use a screen reader on a wide window.
- **Happens:** "Filters" is announced the same open or closed; only the icon changes.
- **Cause:** `lib/ui/pages/search/search_page.dart:184-192`.
- **Confidence:** Confirmed by reading.
- **Fix direction:** Report the expanded state. S.

## On a phone

### Q11 — The keyboard stays over the results (annoying)

- **Steps:** Type a title and scroll the results.
- **Happens:** The keyboard keeps covering half of them until it is closed by hand.
- **Expected:** Scrolling puts it away.
- **Cause:** `lib/ui/pages/search/search_page.dart:104-106` leaves the scroll view's keyboard behaviour at manual.
- **Confidence:** Confirmed by a widget test.
- **Fix direction:** Dismiss on drag for touch. S.

### Q21 — The field has room for about 14 characters (annoying)

- **Steps:** On a 360 wide phone type a title; repeat with large text.
- **Happens:** The Filters label, the search icon and the clear button leave about 110 of 360 for text, and about half that at twice the text size.
- **Expected:** Most titles fit.
- **Cause:** `lib/ui/pages/search/search_page.dart:162-193` keeps the labelled button beside the field at every width.
- **Confidence:** Calculated from the component sizes.
- **Fix direction:** An icon button on phones; active filters already show as chips below. S.

### Q28 — Autocorrect can change titles (annoying)

- **Steps:** Type a title that is not a word, such as `andor`, followed by a space.
- **Happens:** The keyboard may replace it.
- **Cause:** `lib/ui/components/inputs.dart:127-143` has no way to turn autocorrect off; Flutter's default is on.
- **Confidence:** Confirmed by reading; the effect depends on the keyboard.
- **Fix direction:** Turn it off for titles. S.

## Filters and order

### Q17 — Sorting by rating lists titles nobody knows (annoying)

- **Steps:** With nothing typed, sort by Rating.
- **Happens:** A list of 10.0 ratings, some from six votes, among 1.1 million titles.
- **Expected:** The best rated titles.
- **Cause:** `lib/search/models.dart:129-146` sends no vote floor. Home's rows do (`lib/home/catalog_rows.dart:35`).
- **Confidence:** Confirmed against live IMDb.
- **Fix direction:** Require votes while browsing by rating, and say so. S.

### Q18 — A year is applied before it is finished (annoying)

- **Steps:** Set a minimum year of 2000, then type `20` in the maximum and pause.
- **Happens:** `20` becomes 1870, the pair is swapped and both fields are rewritten under the cursor.
- **Expected:** Nothing happens until the year is complete.
- **Cause:** `lib/ui/pages/search/search_filters.dart:84-86` clamps any number; `lib/ui/components/range_field.dart:91-98` swaps on every pause.
- **Confidence:** Confirmed by a widget test.
- **Fix direction:** Ignore partial years; swap only on leaving the field. S.

### Q19 — Closing the filters drops what was just typed (annoying)

- **Steps:** On desktop type a year and press Filters to close them within a second.
- **Happens:** The filter is not applied and the text is gone.
- **Expected:** It applies.
- **Cause:** `lib/ui/components/range_field.dart:77` cancels the pending change with the field. The phone sheet is fine.
- **Confidence:** Confirmed by a widget test.
- **Fix direction:** Leave the field before closing. S.

### Q27 — The direction button does not say what it does (polish)

- **Steps:** Hover the arrow while sorted by popularity.
- **Happens:** "Ascending", with an up arrow, for most popular first.
- **Expected:** "Most popular first".
- **Cause:** `lib/ui/pages/search/search_toolbar.dart:73-79`.
- **Confidence:** Confirmed by reading.
- **Fix direction:** Name the order. S.

## History and privacy

### Q12 — There are no recent searches (annoying)

- **Steps:** Search, restart the app, and look for the same thing again.
- **Happens:** It has to be typed again, which is slow on a TV.
- **Expected:** Recent searches while the field is empty, with a way to clear them.
- **Cause:** Not built.
- **Confidence:** Confirmed by reading.
- **Fix direction:** Keep a few on the device only. M.

### Q20 — A failed search writes what was typed to the log (annoying)

- **Steps:** Search while offline, then share the log for support.
- **Happens:** The log names the search.
- **Expected:** The reason without the text.
- **Cause:** `lib/search/notifier.dart:120` logs the term at warning. Suggestions would add another leak, as `lib/shared/net/interceptors/request_logging.dart:20` logs failed paths and theirs contains the term.
- **Confidence:** Confirmed by reading.
- **Fix direction:** Leave the text out of both. S.

## Needs checking in the running app

- macOS: Cmd+F is also the Edit menu's Find item, which may take it before Flutter does. Cmd+K has no such item.
- Android TV: opening, closing and reopening the on-screen keyboard, and Down afterwards.
- Phone: whether pressing Search again reopens a keyboard that Back closed.
- Input methods for Japanese, Korean and Chinese: Down must still choose a candidate while composing.
- Whether desktop platforms select the text themselves when the field takes focus.
- Screen readers: the count is a live region; check it is not read on every pause while typing.
- Twice the text size at 320 wide: the count beside the sort control.

## Checked and fine

- Answers arriving out of order: each search cancels the last and a late answer is dropped (`test/search/notifier_test.dart`).
- Accents and curly apostrophes: `amelie` and `ocean’s eleven` with either apostrophe find the right titles.
- Pages load ahead, drop duplicates, and a failed page keeps the earlier ones with its own retry.
- Pressing a result twice opens one page. Query, filters and scroll position survive visiting other pages.
- List marks on results are live.
- No results with filters on offers to clear them.
