# UI test dispositions

Pre-cleanup snapshot of the [complete audit](test-suite-audit.md), 2026-12-13.
[Implemented changes and current test runs](README.md).

Each row records a decision for the entire file. A Trim row preserves all
cases except the exact families named in the linked audit actions. Keep means
the reviewed contracts are distinct enough to retain; it is not a claim of
exhaustive code coverage. Case counts are expanded baseline runner cases,
including explicitly skipped benchmarks. Tool/native exceptions are noted.

| File | Cases | Decision | Reason / surviving coverage |
| --- | ---: | --- | --- |
| [test/ui/app_activity_test.dart](../../test/ui/app_activity_test.dart) | 1 | Keep | Hidden/minimized/background states freeze tickers without remounting or stopping background timers; inactive focus remains visible. |
| [test/ui/app_icon_controller_test.dart](../../test/ui/app_icon_controller_test.dart) | 4 | Keep | Native chrome/icon ordering and platform splash persistence inspect actual method calls and theme colors. |
| [test/ui/app_shell_test.dart](../../test/ui/app_shell_test.dart) | 6 | Trim R1 | Replace three broad page sweeps with shared nine-case layout owner; retain all Back/navigation regressions. |
| [test/ui/app_termination_test.dart](../../test/ui/app_termination_test.dart) | 2 | Keep | Dock-mode restoration and native quit cleanup ordering differ from generic service disposal. |
| [test/ui/back_gesture_test.dart](../../test/ui/back_gesture_test.dart) | 5 | Keep | Keys/mouse/swipe thresholds, row-scroll conflict and no-op Back eligibility are distinct input routes. |
| [test/ui/blurred_image_test.dart](../../test/ui/blurred_image_test.dart) | 2 | Keep | Raster bounds, stale load rejection and image disposal inspect actual image ownership/pixels. |
| [test/ui/brand_icon_test.dart](../../test/ui/brand_icon_test.dart) | 2 | Keep | Explicit/system live theme changes select logo/icon variants and saved splash mode; broad light/dark smoke cannot replace it. |
| [test/ui/budget_prompt_test.dart](../../test/ui/budget_prompt_test.dart) | 2 | Keep | Raise/skip answers the pending budget request and advances the prompt queue. |
| [test/ui/clear_color_test.dart](../../test/ui/clear_color_test.dart) | 1 | Keep | Small direct test protects the app's clear-color extension; component hover tests are a separate consumer contract. |
| [test/ui/continuity_card_test.dart](../../test/ui/continuity_card_test.dart) | 3 | Trim R7 | Run show/dismiss once instead of in both themes; retain separate suppression by an existing local player. |
| [test/ui/copy_prompt_test.dart](../../test/ui/copy_prompt_test.dart) | 8 | Keep | Countdown/touch cancellation, local saved streams, mixed season copies and explicit torrent fallback are different decisions. |
| [test/ui/credits_countdown_test.dart](../../test/ui/credits_countdown_test.dart) | 4 | Keep | Detection arriving late, seeking/rewinding and live auto-play settings require separate countdown resets. |
| [test/ui/desktop_tray_controller_test.dart](../../test/ui/desktop_tray_controller_test.dart) | 1 | Rework O3 | Keep icon replacement/listener cleanup and absorb late-initialization disposal race from platform audit file. |
| [test/ui/downloaded_track_test.dart](../../test/ui/downloaded_track_test.dart) | 8 | Rework Q3 | Keep gap mapping, bounded painting and pixel comparisons in both palettes/styles; rename first test to shared DownloadedTrack behavior since it mounts one instance. |
| [test/ui/downloads_test.dart](../../test/ui/downloads_test.dart) | 18 | Keep | Real page contains season controls, review policy, queue states and long labels; shared shell's omitted Downloads page does not cover it. |
| [test/ui/elsewhere_test.dart](../../test/ui/elsewhere_test.dart) | 7 | Keep | Finished/partial peer state, local precedence, copy actions and title-to-Downloads routing have distinct consumers. |
| [test/ui/episode_destination_test.dart](../../test/ui/episode_destination_test.dart) | 1 | Keep | Reduced-motion reveal checks visible row bounds and temporary steady highlight. |
| [test/ui/episode_loading_test.dart](../../test/ui/episode_loading_test.dart) | 8 | Trim R7 | Keep normal/large text end-screen transitions once each and one up-next geometry case; retain queue failure and shelf anchoring cases. |
| [test/ui/error_toasts_test.dart](../../test/ui/error_toasts_test.dart) | 1 | Keep | Report UI shows details, writes clipboard and dismisses the toast; report queue tests do not exercise UI wiring. |
| [test/ui/featured_artwork_test.dart](../../test/ui/featured_artwork_test.dart) | 2 | Keep | Rapid outgoing-image replacement and adjacent/wraparound preloading protect separate image lifecycle behavior. |
| [test/ui/github_star_prompt_test.dart](../../test/ui/github_star_prompt_test.dart) | 2 | Keep | Launch threshold/persistence and artwork changes retaining the same dialog route are different prompt contracts. |
| [test/ui/home_section_test.dart](../../test/ui/home_section_test.dart) | 2 | Keep | Above-view additions/removals and offset clamping protect scroll anchoring, not just layout fit. |
| [test/ui/hover_preview_lifecycle_test.dart](../../test/ui/hover_preview_lifecycle_test.dart) | 3 | Keep | List-menu mounting and dismissal during ticker/route rebuild protect lifecycle beyond normal hover open/close. |
| [test/ui/inert_test.dart](../../test/ui/inert_test.dart) | 1 | Keep | Covered shell retains text/scroll state while suppressing paint/tickers; page stack does not measure all these states. |
| [test/ui/launch_dialog_test.dart](../../test/ui/launch_dialog_test.dart) | 11 | Keep | Visible launch countdown, touches, filters, exact/close/miss and peer/local choices integrate controls with launch state. |
| [test/ui/lists_page_test.dart](../../test/ui/lists_page_test.dart) | 3 | Keep | All sections have different data/layout fixtures and are absent from the shell map; three widths remain purposeful. |
| [test/ui/manual_verification_test.dart](../../test/ui/manual_verification_test.dart) | 8 | Trim R3 | Four outcome/action paths once plus one light-theme smoke; retain progress, retry, close and late-result behavior. |
| [test/ui/motion_test.dart](../../test/ui/motion_test.dart) | 2 | Keep | Actual repaint count, pause and reduced-motion reset test animation performance/lifecycle rather than theme constants. |
| [test/ui/offline_home_test.dart](../../test/ui/offline_home_test.dart) | 6 | Keep | Phone/desktop offline content composition, empty state, retry and shelf stability use distinct content from online page smoke. |
| [test/ui/page_stack_test.dart](../../test/ui/page_stack_test.dart) | 4 | Rework Q4 | Keep lazy mount/state/fade/pointer cases; add actual focus traversal to the test currently claiming focus but only asserting hit tests. |
| [test/ui/pairing_sheet_test.dart](../../test/ui/pairing_sheet_test.dart) | 1 | Keep | Successful result survives the closing animation before pairing resets; transport success cannot prove UI lifetime. |
| [test/ui/person_page_test.dart](../../test/ui/person_page_test.dart) | 4 | Keep | Stacked navigation, filmography filtering, role dedup and life labels are different person-page behaviors. |
| [test/ui/pick_up_action_test.dart](../../test/ui/pick_up_action_test.dart) | 1 | Keep | Actual ref action opens caught-up episodes or retries failed lookup without launching episode one; button callback stubs cannot prove it. |
| [test/ui/pick_up_button_test.dart](../../test/ui/pick_up_button_test.dart) | 9 | Keep | Both theme colors are explicitly asserted and text scales check stable geometry; keep action/failure branches. |
| [test/ui/pick_up_resume_test.dart](../../test/ui/pick_up_resume_test.dart) | 1 | Keep | Covered provider invalidation on returning to the page must be build-safe; normal resume selection does not exercise this lifecycle. |
| [test/ui/playback_verification_test.dart](../../test/ui/playback_verification_test.dart) | 10 | Trim R3 | Retain two record/reverification races; reduce eight outcome/theme combinations to four actions plus one light-theme smoke. |
| [test/ui/player_bar_visibility_test.dart](../../test/ui/player_bar_visibility_test.dart) | 2 | Keep | Fade completion unsubscribes; reversing the fade must retain the existing subscription and current state. |
| [test/ui/player_buffering_test.dart](../../test/ui/player_buffering_test.dart) | 2 | Keep | Spinner grace and frame-step suppression are UI mapping of buffering state, separate from native/cache buffering signals. |
| [test/ui/player_mini_shortcut_test.dart](../../test/ui/player_mini_shortcut_test.dart) | 2 | Keep | Repeated expansion versus focused text entry distinguishes keyboard routing and key-repeat behavior. |
| [test/ui/player_panel_close_test.dart](../../test/ui/player_panel_close_test.dart) | 2 | Keep | Both theme-specific disabled colors are asserted while panels suppress close/dock; retain the fullscreen/nonfullscreen behavior. |
| [test/ui/player_queue_preview_test.dart](../../test/ui/player_queue_preview_test.dart) | 5 | Trim R7 | Keep previous and next hover/action cases once each plus loading geometry; remove duplicated theme executions. |
| [test/ui/player_settings_panel_test.dart](../../test/ui/player_settings_panel_test.dart) | 2 | Keep | Popup/fullscreen panel transitions also inspect picture shrinking, submenu state, restoration and close; responsive shape-only tests do not replace them. |
| [test/ui/player_shortcuts_dialog_test.dart](../../test/ui/player_shortcuts_dialog_test.dart) | 22 | Trim R2 | Reduce 20 open/close layout combinations to four representatives; retain both palette-specific hover/fade tests. |
| [test/ui/player_subtitles_test.dart](../../test/ui/player_subtitles_test.dart) | 11 | Trim R7 | Keep one each of default/Off/pending-SRT actions and both compact sizes once; preserve paused full/mini/pop-out round trips. |
| [test/ui/player_system_shortcuts_test.dart](../../test/ui/player_system_shortcuts_test.dart) | 2 | Keep | Shortcut dispatch, repeat suppression and Command-Q passthrough are action routing, not dialog labels. |
| [test/ui/player_torrent_stats_test.dart](../../test/ui/player_torrent_stats_test.dart) | 7 | Trim R7 | Keep compact/full upload updates once each; retain byte-baseline, complete-stream transition and no-torrent cases. |
| [test/ui/player_view_test.dart](../../test/ui/player_view_test.dart) | 1 | Keep | Closing a mini session retains outgoing chrome until a new session resets it; keyboard expansion is a different transition. |
| [test/ui/poster_card_test.dart](../../test/ui/poster_card_test.dart) | 1 | Keep | Actual play and info affordances invoke different callbacks without cross-triggering. |
| [test/ui/remote_navigation_test.dart](../../test/ui/remote_navigation_test.dart) | 2 | Keep | Remote focus/scroll activation and seek behavior must remain after reducing input-mode layout cross products. |
| [test/ui/responsive_desktop_test.dart](../../test/ui/responsive_desktop_test.dart) | 26 | Trim R1 | Move 12 broad page sweeps to shared owner; keep gutters, cast composition, filters, panels, squat previews and long download rows. |
| [test/ui/responsive_mobile_test.dart](../../test/ui/responsive_mobile_test.dart) | 45 | Trim R1 | Move eight broad sweeps to shared owner; retain reachability, keyboard, sheets, scaled dialogs, panels and mini-player safe areas. |
| [test/ui/responsive_tablet_test.dart](../../test/ui/responsive_tablet_test.dart) | 35 | Trim R1 | Move 18 broad size/input/text sweeps; retain input targets/hints, long press, swipe, launch fit and medium composition. |
| [test/ui/reviews_loading_test.dart](../../test/ui/reviews_loading_test.dart) | 2 | Trim R7 | Run loading/empty transition once while preserving all three width checks in its body; theme loop has no color assertion. |
| [test/ui/search_page_test.dart](../../test/ui/search_page_test.dart) | 4 | Keep | Lazy mount, compact versus desktop filter controls and debounced year editing are widget-to-provider integration. |
| [test/ui/season_watched_button_test.dart](../../test/ui/season_watched_button_test.dart) | 2 | Trim R7 | Run season unwatch action once; retain confirmation, icon/tooltip transition and unchanged later-season progress. |
| [test/ui/seek_preview_test.dart](../../test/ui/seek_preview_test.dart) | 5 | Keep | Both track widths and palettes assert bounded image geometry and black backing; delayed chapter-label appearance is separate. |
| [test/ui/series_standing_loading_test.dart](../../test/ui/series_standing_loading_test.dart) | 4 | Trim R7 | Run normal and enlarged text once each; remove theme multiplication while preserving resolution and anchored following content. |
| [test/ui/settings_controls_test.dart](../../test/ui/settings_controls_test.dart) | 7 | Keep | Validation must reject keyboard and blur submissions without saving and preserve blank/unbounded values; validators alone do not exercise controls. |
| [test/ui/settings_page_test.dart](../../test/ui/settings_page_test.dart) | 19 | Relocate O1 | Keep widget edits/navigation/search and all-category fit; move four pure defaults/migration/serialization tests to settings owners. |
| [test/ui/settings_validation_test.dart](../../test/ui/settings_validation_test.dart) | 3 | Keep | Proxy hostname/IPv4/IPv6 acceptance and invalid syntax are cheap rule tables, separate from control error presentation. |
| [test/ui/skeleton_test.dart](../../test/ui/skeleton_test.dart) | 3 | Keep | Per-theme animation/resting fills and inherited text geometry/color are explicit appearance contracts. |
| [test/ui/skip_button_test.dart](../../test/ui/skip_button_test.dart) | 7 | Keep | Pause, settings changes, dismissal and outgoing-fade double-fire have distinct timer/action semantics. |
| [test/ui/skip_settings_test.dart](../../test/ui/skip_settings_test.dart) | 2 | Keep | Drag handle and accessible non-drag source reorder are different input paths into persisted settings. |
| [test/ui/stats_swarm_test.dart](../../test/ui/stats_swarm_test.dart) | 2 | Keep | Diagnosis-to-metric mapping and visible sections both matter; stats export/native diagnosis exercise different schemas. |
| [test/ui/title_format_test.dart](../../test/ui/title_format_test.dart) | 2 | Keep | App formatting helpers have explicit compact-count, clock and episode-code behavior at negligible test-body cost. |
| [test/ui/title_link_test.dart](../../test/ui/title_link_test.dart) | 6 | Keep | Independent click/key/hover routes retain series/episode destination without accidentally playing the card. |
| [test/ui/title_page_test.dart](../../test/ui/title_page_test.dart) | 22 | Trim R7 | Keep compact and desktop populated season/review traversal once each; retain deep links, hover cancellation, stack and season controls. |
| [test/ui/track_labels_test.dart](../../test/ui/track_labels_test.dart) | 2 | Keep | Distinct sidecar numbering/codes, metadata precedence, unknown names and forced/SDH variants protect labels, not track selection. |
| [test/ui/track_selection_test.dart](../../test/ui/track_selection_test.dart) | 4 | Trim R7 | Run native audio and stale-subtitle polling scenarios once each; all assertions are selected values/state, not palette styling. |
| [test/ui/update_navigation_test.dart](../../test/ui/update_navigation_test.dart) | 2 | Trim R7 | Run prepare-and-install callback sequence once; theme loop asserts no appearance property. |
| [test/ui/window_startup_test.dart](../../test/ui/window_startup_test.dart) | 3 | Keep | Activation-before-reveal and fullscreen/maximize ordering inspect real method-channel lifecycle sequencing. |

Files reviewed in this ledger: **71**.
