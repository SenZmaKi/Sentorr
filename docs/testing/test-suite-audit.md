# Complete test audit and trimming plan

2026-12-13. R1–R7, O1–O5, Q1–Q4 and D1 below are implemented.
[Execution and performance results](README.md) record current totals and commands.
The file ledgers and baseline below describe the original audited snapshot;
concurrent preview and skip work was preserved.

## Result

The cleanup retains distinct behavior and failure paths. It removes **79 repeated
app case executions**, replaces broad page sweeps with the shared nine-case matrix,
moves two opt-in benchmarks outside default discovery, and removes three empty
native test methods. Four weak or misleading contracts were corrected, and
misplaced settings/platform/helper code now belongs to its proper owner.

Files marked Keep are deliberate retention decisions, including the lab and skip
tests. The table and detailed ledgers retain the original audit snapshot.

| Disposition | Files | Meaning |
| --- | ---: | --- |
| Keep | 258 | Retain the distinct reviewed contracts. |
| Trim | 21 | Remove only the named repetitions, preserving other cases. |
| Rework | 7 | Transfer assertions, strengthen a weak contract or correct its claim. |
| Relocate | 5 | Move cases to their owner or explicit benchmark invocation. |
| Remove | 3 | Empty generated native test methods with no assertions. |
| Total | 294 | Every discovered test file is accounted for exactly once. |

The file-by-file decisions, case counts and preservation reasons are in:

- [UI: 71 files](test-audit-ui.md).
- [Playback, downloads and integrity: 65 files](test-audit-playback.md).
- [Sync, torrent engine and tools: 66 files](test-audit-sync-engine.md).
- [Domain and infrastructure: 92 files](test-audit-domain.md).

## Scope and measured baseline

Reviewed scenario names, assertion subjects, parameter matrices, fixtures,
production imports, cross-file duplication and CI discovery boundaries. Suspected
overlaps were checked against their full scenarios and relevant implementation.
The ledger records a decision per file; it does not claim exhaustive code or
mutation coverage. Supporting fixtures/data are considered dependencies, not
additional test entry points.

| Scope | Files | Lines | Declared tests |
| --- | ---: | ---: | ---: |
| App `test/` | 259 | 39,964 | 1,250 |
| Torrent package | 30 | 3,775 | 103 |
| Streaming lab | 1 | 135 | 7 |
| Release Python tests | 1 | 68 | 2 |
| Generated macOS runner tests | 3 | 36 | 3 empty methods |

Dart declaration counts are lexical; loops expand them into additional cases.
Native runner tests are the app, codec lab and streaming lab `RunnerTests.swift`.

| Execution | Result | Elapsed |
| --- | --- | ---: |
| App, serial, headless | 1,500 passed; two opt-in benchmarks skipped | 402.0 s |
| Torrent package, serial | 115 passed; no skips | 58.6 s |
| Release Python tests with isolated Pillow dependency | Two passed | 7.8 s |
| Streaming lab | Not executed: missing local package configuration; Flutter failed during setup | — |
| Empty native methods | Source inspected; no behavior to execute | — |

App/package results are from the immediately preceding audit run against this
working tree. The commands started concurrently, so timings include contention
and are not a CI prediction. No visible app/browser/device verification was used.
The Python run initially lacked Pillow, then passed with that dependency isolated
using `uv run --no-project --with pillow python -m unittest discover -s tool/release/tests -v`.
The lab's setup failure is not a reason to delete its seven real HTTP tests.

Current CI runs `flutter test --no-pub --concurrency=1`, then package
`dart test --concurrency=1`. It does not run the lab or Python tests. Live torrent
provider probing is already scheduled/manual. Keep that separation.

App suite-loading events took 190.3 seconds and test bodies 209.0 seconds.
The original page/shortcuts/verification matrix families took 32.2 seconds in
bodies. The additional theme repetitions below are also small UI cases. Expect
maintenance improvement and a modest speed improvement, not a dramatic speedup
from case count alone. No post-trim speedup has been measured.

## Implemented trimming decisions

### R1: One owner for whole-page layout smoke coverage — 32 fewer cases

Replace these broad families, leaving their targeted interaction tests intact:

| Current owner / family | Current | Replacement |
| --- | ---: | ---: |
| `ui/app_shell_test.dart`: every destination lays out | 3 | Shared matrix |
| `ui/responsive_mobile_test.dart`: pages on phones lay out | 8 | Shared matrix |
| `ui/responsive_tablet_test.dart`: pages lay out | 18 | Shared matrix |
| `ui/responsive_desktop_test.dart`: pages lay out | 12 | Shared matrix |
| Total | 41 | 9 |

Create `test/ui/page_layout_test.dart` owning these nine combinations:

| Layout | Input | Text scale | Theme |
| --- | --- | ---: | --- |
| Small phone portrait | Touch | 1× | Dark |
| Short phone landscape | Touch | 2× | Dark |
| Tablet portrait | Touch | 1× | Dark |
| Tablet landscape | Touch | 2× | Dark |
| Small window | Pointer | 1× | Dark |
| Laptop | Pointer | 2× | Dark |
| Wide desktop | Pointer | 1× | Dark |
| Phone portrait | Touch | 1× | Light |
| Tablet portrait | Remote | 1× | Dark |

Assert both successful layout and arrival at the intended Home/Search/Settings/
title page. The current shell page map omits actual Lists and Downloads pages;
its destination loop is not evidence those pages were tested. Retain the separate
Lists-section, Downloads-state and Settings-category sweeps for their real content.

Keep explicit contracts for reachable controls, keyboard avoidance, safe areas,
touch/pointer targets, remote actions, sheets/floating/docked panels, ultrawide
insets, short-window previews, title/cast composition and long download labels.
Those are not interchangeable with a no-exception smoke test.

Add **one table-driven boundary test** for width classification at 599/600,
959/960, 1439/1440 and short-height classification at 479/480. Check the
compact-before-short precedence in `PlayerLayout`. This adds one execution;
widget smoke tests remain necessary to establish that real content fits.

### R2: Shortcuts dialog — 16 fewer cases

In `ui/player_shortcuts_dialog_test.dart`, replace 20 viewport × theme open/close
cases with four: narrow phone with large text, short landscape, regular pointer
window and one light-theme representative. Assert the close action is reachable
and short content can scroll. Preserve both existing hover/fade cases: they
inspect palette-dependent appearance rather than repeating behavior blindly.

### R3: Verification — six fewer cases

In each of `ui/manual_verification_test.dart` and
`ui/playback_verification_test.dart`, replace eight outcome × theme cases with
four outcomes in one theme plus one light-theme smoke: eight → five per file.
Keep valid, damaged, inconclusive and unavailable paths, progress, retry, recovery
callbacks and late completion after dismissal/navigation. Keep the two standalone
playback record-replacement/reverification races. The manual and playback entry
points remain independently tested because their callbacks differ.

### R4: Full-disk playback — one fewer case

Consolidate “a storage error such as a full disk…” from
`player/torrent_playback_test.dart` into “a full disk surfaces…” in
`player/torrent_playback_failover_test.dart`. The surviving scenario must have
alternative candidates and assert failed status, the original storage error,
no next candidate, no acquisition of another torrent **and engine release**.
The older test supplies release coverage; the failover test supplies no-retry
coverage. Preserve both before deleting the older scenario.

### R5: Legacy proxy credentials — one fewer case

Remove “credentials left in the file move to the keychain” from
`settings/network_settings_test.dart`. Keep “a login left in the file moves to
the keychain and off disk” in `settings/repository_test.dart`, which also checks
immediate migration and scrubbing the `.bak` file. Retain the separate test for
saving credentials, keychain-write deduplication and reading them back.

### R6: Unreadable route — one fewer case

Fold the combined bad-proxy/bad-interface input from the final
`settings/repository_test.dart` case into the existing unreadable-route scenarios
in `settings/network_settings_test.dart`, then remove the shorter redundant case.
Preserve the actual fail-closed engine configuration, unknown-kind persistence,
invalid interface, combined input and explicit route selection clearing invalid
state. Use input rows inside existing tests, rather than adding another execution
with the same assertions.

### R7: Remove theme multiplication where no theme property is asserted — 22 fewer cases

Run the following behavior/geometry families once per meaningful state or size:

| UI file / family | Current | Retain | Removed |
| --- | ---: | ---: | ---: |
| `continuity_card`: show/dismiss | 2 | 1 | 1 |
| `season_watched_button`: selected-season unwatch | 2 | 1 | 1 |
| `update_navigation`: prepare/install action | 2 | 1 | 1 |
| `track_selection`: native audio and stale subtitle selection | 4 | 2 | 2 |
| `player_queue_preview`: previous/next hover actions | 4 | 2 | 2 |
| `player_subtitles`: default, Off, pending SRT and two compact sizes | 10 | 5 | 5 |
| `episode_loading`: end-screen text scales and up-next geometry | 6 | 3 | 3 |
| `series_standing_loading`: normal/enlarged text | 4 | 2 | 2 |
| `reviews_loading`: loading-to-empty, all width checks retained | 2 | 1 | 1 |
| `player_torrent_stats`: compact/full upload updates | 4 | 2 | 2 |
| `title_page`: populated compact/desktop season and review traversal | 4 | 2 | 2 |
| Total | 44 | 22 | 22 |

Retain every other case in those files. In particular, preserve subtitle
full/mini/pop-out round trips, queue loading, existing-player suppression,
verification races and title navigation/hover behavior.

Do **not** apply this mechanically to all theme loops. Keep both palettes where
assertions inspect theme colors or actual pixels: brand/native icons, pickup
button fills, skeleton fills, disabled panel controls, seek-preview backing,
downloaded gap painting and shortcut hover/fades. Keep distinct text scales,
input modes, layout shapes and state transitions where they exercise behavior.

## Ownership and quality corrections

These are complete decisions; they do not depend on another audit.

- **O1 — Settings:** Move the final four pure tests from
  `ui/settings_page_test.dart` into settings model/network tests. Split the last
  `player/torrent_lookup_test.dart` case so serialization/default/bad-value checks
  live in `settings/torrent_settings_test.dart`; keep `torrentPreferencesFor`
  mapping, including disabled batch selection, in the player tests. Expand the
  main non-default settings fixture. Keep narrower invalid/legacy-value cases:
  the current “every section” fixture does not set every field. Preserve case
  count for these moves; fewer assertions are not an invented case-count saving.
- **O2 — Fixtures:** Extract reused helpers from test entry points. Thirteen app
  files import other test files: queue settle helpers, audio/caption fakes,
  `ControlledIntegrity`, ranking releases and library entries. Package diagnostics
  also imports `TestBytes` from its media-server test. Move these into small support
  files; reuse existing `engine_support.dart` for native setup. Keep scenarios
  separate rather than merging unrelated regressions into large feature files.
- **O3 — Platform:** Split `platform_audit_regression_test.dart`: its three
  notification cases go to `test/notifications/service_test.dart`; its late tray
  initialization/disposal race goes to `ui/desktop_tray_controller_test.dart`.
  Retain all assertions, platform overrides and channel cleanup.
- **O4 — Images:** Move the unrelated image-rendition case from
  `shared/net/reconnect_test.dart` to `test/imdb/images_test.dart`; keep all three
  reconnection/retry cases. This is ownership cleanup, not a runtime saving.
- **O5 — Benchmarks:** Move both tests in `player/preview_native_audit_test.dart`
  to `tool/preview_audit/preview_benchmark_test.dart`. Keep explicit Flutter test
  invocation, environment flags and result files, and update the tool README and
  comparison commands. They remain available while leaving default discovery.
- **Q1 — Backup:** The “history and followed series” round-trip test supplies an
  empty following snapshot and only asserts emptiness. Populate one non-default
  followed series and verify its round-trip identity/progress/notification choices.
- **Q2 — Focus:** Rename “disabled behavior and pop-out…” to the disabled-setting
  contract it actually exercises. No pop-out is constructed; do not claim coverage
  of that path from this test.
- **Q3 — Downloaded track:** Rename “both track consumers…” to shared
  `DownloadedTrack` precedence. It mounts one instance, not both UI call sites.
  Preserve its indexed-versus-cache assertions and all painting tests.
- **Q4 — Page stack:** The test claiming pointer **and focus** currently asserts
  hit-testable widgets only. Retain its pointer checks and add actual focus
  traversal/activation proving an inactive page cannot receive focus.
- **D1 — Native placeholders:** Remove the three generated empty `testExample`
  methods in the app/codec-lab/streaming-lab macOS test files. Keep target
  scaffolding. These methods establish no behavior and do not run in current CI.

## Explicit retention decisions

Keep all 30 torrent-package test files. Native parser/worker/HTTP paths, exact
bytes, piece write readiness, current-versus-legacy restart and resource ownership
are different boundaries from pure parser/scheduler tests. The slow restart
variants are not redundant just because they share setup.

Keep sync/backup trust and race cases: pre-read versus mid-stream revocation,
finished versus buffered media, merge versus durable publication, replacement
owners, delayed responses and logical clocks can fail independently. A timeout
awaiting actual upstream release is a valid assertion even without `expect()`.

Keep domain persistence tests alongside the shared store tests. Invalid JSON,
invalid UTF-8, a bad domain envelope, unsupported future schema and a malformed
neighboring record require different recovery/refusal behavior. Keep parser
fixture variants and ranking policies; similar release names are not proof of
identical input paths.

Keep both complete integrity integration files, native hashing/repair and
behavioral verification UI. Stubbing a verdict does not establish real repaired
bytes or resumed playback. Keep skip detection/source precedence/frame timing/
countdown/store/UI cases: the reviewed assertions cover different stages, even
though that feature is uncommitted.

Keep the seven streaming-lab HTTP cases. The lab still constructs its own
`MediaServer` in `lib/engine/lab_session.dart`; production-package success does
not validate that implementation. Keep both release Python tests: scratch output
and branding identity checks are appropriate release-script contracts.

## Implementation checks

The complete R1–R7/O1–O5/Q1–Q4/D1 scope above is implemented. Unrelated application
and preview work remains intact. A skip-test teardown race found during serial
validation was fixed by awaiting its actual pending store writes before deleting
temporary files; its existing scenarios and assertions are unchanged.

The cleanup removes 79 repeated executions and adds one boundary case. Two skipped
benchmarks moved out of discovery. Six new skip-feature cases were already present
when implementation began, so the actual app total is **1,428**, rather than the
original audit's projected 1,422. The native package retains all **115** cases.

Formatting and analysis passed. Deliberate full-disk-retry, unsanitized-backup and
shifted-breakpoint faults in a disposable source copy were all rejected by the
surviving tests. Native shard membership exactly matches the original full package,
without overlaps or omissions. The local runner propagates any shard failure;
CI's existing required check now aggregates all test jobs.

[Current measurements, validation results and commands](README.md) distinguish
passing runs from the serial diagnostic that exposed the corrected teardown race.
