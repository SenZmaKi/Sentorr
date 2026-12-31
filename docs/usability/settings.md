# Settings usability audit

## Summary

30 findings: **0 broken, 8 painful, 19 annoying, 3 polish**. Source audit only; the app was not run and tests were not executed. Issues already in the other reports are left out. The five most worth fixing are:

- **S1** Picking Custom can delete downloads before a number is typed.
- **S2** Reset removes VPN and proxy protection without naming it.
- **S6** Notification switches stay on when the system blocks them.
- **S15** Typed values are lost on phones when you leave the page.
- **S5** A blocked VPN or proxy looks like dead torrents everywhere else.

## Settings that change more than you asked

### S1 — Choosing Custom applies a limit before you type one, and can delete files (painful)

- **Steps:** Set Space for downloads to 250 GB with well over 50 GB used, some of it automatic. Open the dropdown and pick Custom, meaning to type 300.
- **Happens:** Custom saves its starting value (50 GB) the moment it is picked. Lowering the budget deletes watched automatic downloads and unwatched smart picks straight away. The same happens with Space for watched torrents (50 GB to Custom saves 10 GB and evicts kept torrents) and Episodes kept per series (All to Custom saves 5 and removes older watched automatic episodes). Nothing asks first.
- **Expected:** Custom starts at the current value and applies only once a number is entered. Lowering a limit that will delete files says how much goes.
- **Cause:** `lib/ui/pages/settings/settings_controls.dart:203-206` `_choose` calls `onChanged(_lastCustom)`, which is `customDefault` when the value was a preset. `lib/library/budget.dart:32-37` and `trim`; `lib/player/stream/session_config.dart:75-81`; `lib/following/auto_downloads.dart:56-62`, `_trim:227-250`. Your own downloads are never deleted.
- **Confidence:** confirmed by reading.
- **Fix direction:** Start Custom from the current value, or wait for a number, and confirm a reduction that deletes. S.

### S2 — Reset settings drops the VPN and proxy without naming them (painful)

- **Steps:** Bind torrents to a VPN interface, leave downloads running, then use Reset settings because something else is misbehaving.
- **Happens:** The confirmation says every setting except the theme and download space returns to default, then explains smart downloads in detail. It never mentions the VPN interface or proxy. The new route applies to the running session, so active torrents can continue over the ordinary connection.
- **Expected:** Reset keeps the route, as it keeps the download budget, or warns about it specifically.
- **Cause:** `lib/settings/notifier.dart` `reset` builds fresh `AppSettings` with only theme and budget; `sections/reset_settings.dart` `resetMessage`; `lib/torrents/engine.dart` reconfigures the live engine whenever `network` changes.
- **Confidence:** confirmed by reading.
- **Fix direction:** Keep `network.proxy` and `networkInterface` on reset, and say so. S.

### S3 — Clear smart downloads starts downloading them again (annoying)

- **Steps:** With Smart downloads on, press Clear to free space.
- **Happens:** The files go, but the feature stays on and nothing records them as unwanted. The changed reserve triggers a refill, which can pick the same titles. The confirmation doesn't say this.
- **Expected:** Say that new ones will download, or offer to turn the feature off at the same time.
- **Cause:** `lib/smart_downloads/controller.dart:168-174` `clear` removes entries without adding dismissals, unlike the single removal at `:162`; `start` listens to `smartReserveProvider` and schedules `refill`.
- **Confidence:** confirmed by reading.
- **Fix direction:** Offer Clear and turn off beside Clear. S.

### S4 — Choosing a proxy type stops torrents before you can enter the address (annoying)

- **Steps:** While something is downloading or streaming, change Proxy from None to SOCKS5.
- **Happens:** The type applies at once with a blank host, and the host, port and login fields only then appear. Torrents fail closed until every field is filled in. The faint 127.0.0.1 hint can pass for a saved value, and there is no way to test the details.
- **Expected:** Fill in the details first, then apply them together, with a check that the proxy answers.
- **Cause:** `sections/traffic_route_group.dart` `editProxy` on `kind`, and the fields under `if (proxy.enabled)`; `packages/torrent_stream/lib/src/config.dart:9-10` says a half-filled proxy fails connections.
- **Confidence:** confirmed by reading.
- **Fix direction:** Edit the proxy as one form with Apply and Test. M.

## Settings that seem to work but do not

### S5 — A blocked torrent route is only explained inside Network settings (painful)

- **Steps:** Bind torrents to a VPN interface, let the VPN drop or come back under another name (macOS numbers these utun4, utun5 and so on), then press Play.
- **Happens:** Torrents stay offline, as intended, but nothing in the player, Downloads or the title page mentions the VPN or proxy. It looks like dead torrents or a broken app.
- **Expected:** Say Torrents are paused because utun4 is down wherever a torrent fails or waits, with a link to the setting.
- **Cause:** `NetworkSettings.routeUnreadable`, the interface and the proxy are shown only in `sections/traffic_route_group.dart`. A search of the player, library, downloads and their pages finds no message that uses them.
- **Confidence:** confirmed by reading that no message exists; check the exact player error in the app.
- **Fix direction:** One route-status provider that the player and Downloads can show. M.

### S6 — Notification switches turn on even when the system refuses (painful)

- **Steps:** Deny notifications for Sentorr in the system, then turn on Allow notifications or New episodes.
- **Happens:** The switch turns on and stays on, and no notification ever arrives. The page never says the system is blocking them, and a new install shows everything on before permission has been asked for.
- **Expected:** Show that the system is blocking notifications, with a button to its settings.
- **Cause:** `sections/notifications_section.dart:21` awaits `requestPermission()` and ignores the result; `lib/notifications/notification_service.dart` returns false when denied, and the show methods only log it.
- **Confidence:** confirmed by reading.
- **Fix direction:** Expose the permission state and show it on this page. S-M.

### S7 — Some Android folders can be chosen that Sentorr cannot write to (painful)

- **Steps:** On Android 11 or later, choose a download folder on an SD card or outside the shared Downloads folder, then download something.
- **Happens:** The picker returns a plain path, which Sentorr saves without testing it. Its manifest has no broad storage access, so writing to many such folders should fail later, as a download error far from the setting. Desktop has the same gap for read-only folders.
- **Expected:** Test the folder when it is chosen and refuse it there with a reason.
- **Cause:** `sections/downloads_section.dart:178-183` and `sections/torrent_files_group.dart:109` save the path directly; file_picker 9.2.3 `FileUtils.getFullPathFromTreeUri` turns the grant into a path; `android/app/src/main/AndroidManifest.xml` declares no storage permission.
- **Confidence:** the missing check is confirmed; which folders fail needs a device.
- **Fix direction:** Write and delete a small test file before saving the setting. S. Real SD card support is L.

### S8 — Greyed-out settings still work, and some that do nothing are not greyed (annoying)

- **Steps:** Turn Smart downloads off and change Keep ready. Turn off Skip intros automatically and look at Skip countdown.
- **Happens:** Keep ready, Share at least, Share for at least, Simultaneous shares and Episodes kept per series fade but can still be changed. Skip countdown, Countdown length and Google Drive's Sync every stay bright when what they depend on is off.
- **Expected:** One rule: a setting that has no effect is disabled and says why.
- **Cause:** `lib/ui/pages/settings/settings_group.dart:203` only changes opacity for `enabled: false`; the controls in `smart_download_group.dart`, `downloads_section.dart` and `auto_download_group.dart` keep their callbacks. `skip_group.dart`, `choosing_section.dart` and `backup_section.dart` pass no `enabled`.
- **Confidence:** confirmed by reading.
- **Fix direction:** Block input and focus in `SettingsTile` when disabled, and set `enabled` on the missing rows. S.

### S9 — Update notifications ignore Allow notifications (annoying)

- **Steps:** On Android, turn Allow notifications off and let an update download.
- **Happens:** An update-ready notification is still sent, though the switch promises to silence everything below it and the setting is documented as silencing every notification.
- **Expected:** The main switch covers updates, or updates get their own switch.
- **Cause:** `lib/downloads/android/service.dart:23-34` calls `showUpdateReady` without reading settings; `lib/settings/notification_settings.dart` `enabled`.
- **Confidence:** confirmed by reading.
- **Fix direction:** Check `notifications.enabled` first. S.

## Limits and choices that do not fit real use

### S10 — Speed limits cannot go below 1 MB/s (painful)

- **Steps:** On a connection with 5 Mbps upload, try to limit sharing to 200 KB/s.
- **Happens:** Only whole megabytes per second are accepted, from 1 up. 1 MB/s is about 8 Mbps, more than many home uploads, so the setting cannot protect calls or browsing. The upload default is unlimited.
- **Expected:** Accept KB/s or decimals.
- **Cause:** `sections/network_section.dart:47-48,64-65` `LimitField` with `min: 1`, `MB/s`; `NumberField` parses whole numbers only. The stored value is already in bytes.
- **Confidence:** confirmed by reading.
- **Fix direction:** Use KB/s, or a unit choice. S.

### S11 — Picking an audio language hides most results, and the warning goes away once you do (painful)

- **Steps:** Set Audio languages to English and play an ordinary English film.
- **Happens:** Any release that doesn't name its language is rejected, which includes most English ones. The warning about this shows only while nothing is selected. A similar setting, Preferred audio language, sits under Streaming and only picks a track, so it is easy to use the wrong one. This list has seven languages; that one has 23.
- **Expected:** Prefer matching releases and keep unlabelled ones lower down, or keep the warning visible after choosing.
- **Cause:** `sections/choosing_section.dart` `_languages` and the `t.languages.isEmpty` subtitle; `lib/torrents/parsing.dart:195-223` returns `languageUnconfirmed`; `sections/streaming_section.dart` Preferred audio language.
- **Confidence:** confirmed by reading.
- **Fix direction:** Rank by language instead of rejecting, and link the two settings. M.

### S12 — Network interfaces are listed by raw name only (annoying)

- **Steps:** Open VPN interface on a Mac with several utun devices, or on Windows with several adapters.
- **Happens:** The list shows names such as utun3 and utun4 with nothing to say which is the VPN. The app already knows each address and which are likely VPNs, but uses that only for sorting.
- **Expected:** Show the address and a Likely VPN label.
- **Cause:** `lib/torrents/network_interfaces.dart` `NetworkDevice` has `address` and `likelyVpn`; `_DevicePicker` in `sections/traffic_route_group.dart` labels by `name`.
- **Confidence:** confirmed by reading.
- **Fix direction:** Use `optionLabelOf`, which `SSelect` already supports. S.

### S13 — Player memory buffers accept any size (annoying)

- **Steps:** Enter 50000 for Player forward buffer.
- **Happens:** It is accepted. There is no upper limit or comparison with the device's memory, and MiB, packets and RAM give little help in choosing. On a phone or TV a large value risks the app being closed during playback.
- **Expected:** A sensible maximum and a few named choices.
- **Cause:** `sections/streaming_section.dart` Player forward and backward buffer set no `max`; `lib/settings/streaming_settings.dart` reads them with no `max`.
- **Confidence:** the missing limit is confirmed; the effect needs a device.
- **Fix direction:** Cap by platform and offer presets. S.

### S14 — Launch at startup always opens the full window (annoying)

- **Steps:** Turn on Launch at startup and Close to tray, then sign in to the computer.
- **Happens:** Sentorr opens its window every time. There is no option to start in the tray, which is the usual reason to launch a downloader at sign-in.
- **Expected:** A Start in tray option.
- **Cause:** `lib/ui/shared/launch_at_startup_manager.dart` registers the app with no argument; `WindowPreferences` in `lib/settings/models.dart` has no such choice.
- **Confidence:** confirmed by reading.
- **Fix direction:** Pass a launch argument and skip the first show. M.

## Typing and moving around

### S15 — On a touch screen, a typed value is lost if you leave without pressing Done (painful)

- **Steps:** On Android, change Simultaneous downloads or the proxy host, then tap All settings or go back without pressing Done.
- **Happens:** The change is dropped with no message. On desktop the same action saves it, because clicking elsewhere leaves the field.
- **Expected:** Leaving the page saves a valid value.
- **Cause:** `lib/ui/pages/settings/settings_controls.dart:39-57` and `text_setting_field.dart` commit only on submit or focus loss, and `dispose` does not commit. Flutter's `EditableText` tap-outside action does not unfocus for touch on Android (`editable_text.dart`, about line 6883).
- **Confidence:** confirmed by reading, including Flutter's source; quick to check on a phone.
- **Fix direction:** Commit when the field is deactivated, or unfocus before changing page. S.

### S16 — A rejected value is erased instead of left for you to fix (annoying)

- **Steps:** Paste http://10.0.0.5:1080 as the proxy host, or type 45 for a value limited to 30.
- **Happens:** The field returns to its old value and a toast explains why, so the whole entry has to be typed again. The text field component can show an error inline, but these fields don't use it.
- **Expected:** Keep what was typed and show the error under the field.
- **Cause:** `lib/ui/pages/settings/settings_controls.dart:74-77` and `text_setting_field.dart` `_commit` restore the old text; `STextField.errorText` is unused here.
- **Confidence:** confirmed by reading.
- **Fix direction:** Hold the invalid text and show `errorText`. S.

### S17 — Turning or resizing the window loses the open category (annoying)

- **Steps:** Pick Network in the sidebar, then narrow the window. Or open Network on a tablet in portrait and rotate it.
- **Happens:** Narrowing returns to the category list. Widening shows Finding torrents instead of the category that was open.
- **Expected:** The same category stays open in both layouts.
- **Cause:** `lib/ui/pages/settings/settings_page.dart:184` sets only `_category`, and `:238` sets only `_opened`.
- **Confidence:** confirmed by reading.
- **Fix direction:** Set both, as `_openFromResults` does. S.

### S18 — Back from a search result loses the search (annoying)

- **Steps:** On a phone, search settings, open a result's category, then go Back. Separately, search and press Back from the results.
- **Happens:** The first returns to the full list with the search cleared. The second leaves Settings for Home rather than clearing the search.
- **Expected:** Back retraces the steps: category, results, list.
- **Cause:** `lib/ui/pages/settings/settings_page.dart:115` clears the query; `:144` claims Back only while a category is open, so `lib/ui/components/app_shell.dart` goes Home.
- **Confidence:** confirmed by reading.
- **Fix direction:** Keep the query beneath the opened category and claim Back while searching. S.

### S19 — Intro sources cannot be reordered with a keyboard or remote (annoying)

- **Steps:** On Android TV or with only a keyboard, try to move IntroDB above Episode audio.
- **Happens:** Reordering needs dragging. Move up and down exist only as screen-reader actions.
- **Expected:** Visible move buttons, or a keyboard shortcut on the row.
- **Cause:** `sections/skip_group.dart:231` `ReorderableDragStartListener`; `customSemanticsActions` in the same builder.
- **Confidence:** confirmed by reading.
- **Fix direction:** Add focusable up and down buttons that call `_move`. S.

## Backup and paired devices

### S20 — Backup messages appear on the wrong row, or nowhere (annoying)

- **Steps:** Import a file that isn't a Sentorr backup. Then import a good one.
- **Happens:** The failure appears under Google Drive, in builds that include it. In a build without Drive it isn't shown at all, so Import seems to do nothing. The success message, Merged the backup into your history, replaces the description under Export. Neither row shows progress.
- **Expected:** Each result appears on the row that was used.
- **Cause:** `sections/backup_section.dart:26-37,71` puts one `_note` on Export; `:104-107` shows `backup.error` only on the Drive row; `lib/backup/notifier.dart` `importFile` and `exportFile` share that error.
- **Confidence:** confirmed by reading.
- **Fix direction:** Keep separate results for import, export and Drive. S.

### S21 — Closing the pairing sheet while waiting can pair only one device (annoying)

- **Steps:** On the device that joined, press Match, then close the sheet while it says Waiting. On the other device, press Match.
- **Happens:** The other device reports Paired and lists this one, which saved nothing. It then stays there as unreachable until it is unpaired by hand.
- **Expected:** Closing the sheet cancels pairing on both.
- **Cause:** `lib/sync/pairing.dart:75-86` `close` tells the host only when `!compare.waiting`; `lib/sync/pairing_host.dart` `hostConfirm` then accepts and saves.
- **Confidence:** confirmed by reading.
- **Fix direction:** Send a cancellation while waiting, or have the host wait for a final acknowledgement. M.

### S22 — Unpairing does not tell the other device (annoying)

- **Steps:** Unpair a laptop from the phone, then open Settings on the laptop.
- **Happens:** The laptop still lists the phone, now as unreachable, with nothing to say it was unpaired. The confirmation suggests both stop together.
- **Expected:** The other device removes the pairing or says it was unpaired.
- **Cause:** `lib/sync/service.dart:143-150` `unpair` removes only the local record.
- **Confidence:** confirmed by reading.
- **Fix direction:** Notify the other device when reachable, and explain a refused connection. M.

### S23 — Raw technical errors are shown as status text (annoying)

- **Steps:** Check for updates offline, or look at a paired device that is switched off.
- **Happens:** The row shows the exception itself, such as a long network error with addresses and codes.
- **Expected:** A short reason in plain words, with details in the log.
- **Cause:** `lib/updates/controller.dart` uses `error.toString()`, shown by `sections/updates_section.dart:40`; `lib/sync/peers.dart` stores `'$error'`, shown by `sections/devices_section.dart` `below`. Backup already translates its errors.
- **Confidence:** confirmed by reading.
- **Fix direction:** Map common failures to messages as `BackupNotifier._fail` does. S.

### S24 — Synced Today says nothing useful about when (polish)

- **Steps:** Look at Google Drive or a paired device a few hours after a sync.
- **Happens:** It says Synced Today or synced today, whether that was one minute or twelve hours ago, although syncing can run every 15 minutes.
- **Expected:** Synced 5 minutes ago.
- **Cause:** `relativeDay` in `lib/ui/shared/title_format.dart:43`, used by `backup_section.dart` and `devices_section.dart`.
- **Confidence:** confirmed by reading.
- **Fix direction:** Add a relative time for the same day. S.

### S25 — Pairing help points to a page that does not exist (polish)

- **Steps:** Try to join a device that isn't ready to pair.
- **Happens:** The message says to open Settings → Devices → Pair a device. The category is called Sync & backup.
- **Expected:** The real path.
- **Cause:** `lib/sync/pairing.dart:191`; `settings_category.dart` `sync`.
- **Confidence:** confirmed by reading.
- **Fix direction:** Take the name from the category. S.

## Updates and maintenance

### S26 — Check for updates never says you are up to date (annoying)

- **Steps:** Press Check for updates on the latest version.
- **Happens:** The button spins, then the row returns to New releases download in the background, exactly as before. It looks as if nothing happened.
- **Expected:** You have the latest version, checked just now.
- **Cause:** `sections/updates_section.dart:42` has one text for `idle`; `lib/updates/controller.dart` `check` returns to `idle` when there is nothing newer. macOS also reports `idle` (`macos/Runner/SparkleUpdateBridge.swift:181-182`).
- **Confidence:** confirmed by reading.
- **Fix direction:** Record the last successful check and show it. S.

### S27 — A long-running app does not look for updates again (annoying)

- **Steps:** On Windows, Linux or Android, leave Sentorr running for weeks, for example in the tray.
- **Happens:** It checks once at launch, so automatic updates don't notice new releases until a restart or a manual check.
- **Expected:** A daily check while running.
- **Cause:** `lib/updates/controller.dart:103` is the only automatic call and there is no timer in `lib/updates/`. macOS uses Sparkle's own schedule, which I did not check.
- **Confidence:** confirmed by reading.
- **Fix direction:** Check daily and on resume when the last check is old. S.

### S28 — Automatic updates use mobile data (annoying)

- **Steps:** On Android with mobile data only, leave Download updates automatically on, its default.
- **Happens:** The update downloads over mobile data. Automatic episode downloads wait for Wi-Fi by default, so this is unexpected, and the setting doesn't mention it.
- **Expected:** Follow the same Wi-Fi rule.
- **Cause:** `lib/updates/controller.dart` `check` starts `download` without a connection check; `automaticOnMobileData` in `lib/settings/download_settings.dart` covers only episodes and smart downloads.
- **Confidence:** confirmed by reading.
- **Fix direction:** Apply the same hold to automatic update downloads. S.

### S29 — Refreshing site addresses gives no response (annoying)

- **Steps:** Press Refresh beside Site addresses because a source has stopped working.
- **Happens:** The button shows no progress and no result. Success with no change, being offline and a rejected list all look the same.
- **Expected:** Show Checking, then Up to date, Updated or the reason it failed.
- **Cause:** `sections/sources_section.dart:65`; `lib/shared/source_directory/repository.dart` `_fetch` catches every failure and only logs it.
- **Confidence:** confirmed by reading.
- **Fix direction:** Return a result from `refresh` and show it. S.

### S30 — Cache sizes stay out of date after lowering a limit (polish)

- **Steps:** Lower Network cache limit below what is in use and watch the size beside it.
- **Happens:** The cache is trimmed, but the size shown doesn't change until the page is reopened or a cache is cleared.
- **Expected:** The size updates after trimming.
- **Cause:** `sections/storage_section.dart` measures in `_usage` once and again only in `_clear`; `SettingsNotifier.update` trims in the background.
- **Confidence:** confirmed by reading.
- **Fix direction:** Measure again after a limit change finishes. S.

## Needs checking in the running app

- S7: which Android folders actually fail, and what the download error says.
- S5: what the player shows when the VPN interface is down, and how long it takes.
- If the torrent engine rejects a network change, `lib/torrents/engine.dart` only logs it, so the page would show a route that isn't in force. I found no ordinary way to cause this.
- Searching builds every category at once. Check typing on a slow phone or TV.
- Large text and 320 px widths: the Name, proxy and Google Drive rows have fixed-width or side-by-side controls.
- Install and restart quits without asking, even during playback or downloads. State is saved first; check that it feels acceptable.

## Checked and fine

- Quick successive edits build on each other, and a failed save undoes the startup and always-on-top changes (`lib/settings/notifier.dart`).
- An unreadable proxy type or interface fails closed, and a half-filled proxy never falls back to a direct connection.
- Clear kept torrents also covers folders used before the torrent folder was changed (`torrent_cache_shared.dart` `_folders`).
- Reset doesn't delete downloads; smart ones become yours, and the message says so.
- The last enabled source can't be turned off, and the row says why.
- Settings search handles synonyms and typos, and says when nothing matches.
- Pairing expiry returns to searching, and closing the sheet before confirming tells the other device.
- Abandoned Google sign-in times out, and a revoked sign-in asks you to connect again.

## Deliberate behaviour worth reconsidering

- Discord status is on by default in builds that support it, so what you watch is shown without being asked.
- The upload limit defaults to unlimited and sharing continues for a day and to 2× after each download.
- Settings aren't included in backups or synced, so a new device has to be set up by hand.
- Several descriptions assume torrent knowledge (uTP, distributed hash table, NAT-PMP). An Advanced group would keep them out of the way.
