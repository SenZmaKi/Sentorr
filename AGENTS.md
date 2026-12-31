# Sentorr

Sentorr streams movies and TV series from torrents. The app is built in Flutter, borrowing and improving Senpwai's structure and reusable infrastructure.

## Design

- For UI, component or theme work, read `DESIGN.md` first and follow its theme ownership and component contracts. Its layered Resend/Vercel direction is locked; implement surface depth and shared appearance through the theme layer.

## Implementation approach

- The primary Flutter reference is `../senpwai/`(Sometimes called Sempy or Sempsth in writing). Inspect the relevant implementation before building an equivalent here.
- Follow its feature-oriented layout: domain features with models, repositories/services and Riverpod notifiers; shared infrastructure under `lib/shared/`; presentation under `lib/ui/`. Adapt and improve the boundaries for Sentorr rather than copying anime-specific assumptions or entire subsystems.
- Reuse suitable code, replacing Senpwai branding, package imports, storage paths and domain coupling. Sentorr must own its data and configuration independently.

## Senpwai reuse pointers

Paths below are relative to `../senpwai/`. Read the relevant branch on demand rather than exploring the whole project every time.

| When working on                                              | Start with                                                                                                                                                                                                          |
| ------------------------------------------------------------ | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Startup, initialization and lifecycle                        | `lib/main.dart`, `lib/ui/components/app_bootstrap.dart`, `lib/shared/app_lifecycle.dart`                                                                                                                            |
| Persistence/DAO concerns, settings and app directories       | `lib/shared/persistence/`, `lib/settings/{models,repository,notifier}.dart`, `lib/tracking/repository.dart`; file-backed repositories, serialized writes, corrupt-file recovery and secure storage                  |
| Dio setup, cookies, caching, cancellation and request limits | `lib/shared/net/`; inspect transport and interceptor dependencies before reuse                                                                                                                                      |
| Torrent/download management, queues and background work      | `lib/downloads/`; start with `manager.dart`, `models.dart`, `in_process_runtime.dart`, `isolate_runtime.dart` and `android_foreground_runtime.dart`; streaming and seek prioritization need Sentorr-specific design |
| Filename parsing and source matching                         | `lib/anitomy/anitomy.dart`, `lib/sources/shared/matcher/`, `lib/sources/shared/fuzzy.dart`; evaluate movie/TV filename handling separately                                                                          |
| Shared widgets, themes and desktop integration               | `lib/ui/components/`, `lib/ui/shared/theme/`, `lib/ui/shared/window_manager.dart`, `lib/ui/shared/desktop_tray_controller.dart`                                                                                     |
| Notifications and app updates                                | `lib/notifications/`, `lib/updates/`; adapt application identity, release sources and platform handling                                                                                                             |

## Owned dependencies

- `../libtorrent_dart/`: our Dart libtorrent bindings. Inspect its high-level API, examples and native build setup for torrent integration; we control the package and can extend it when needed.
- `../anitomy_dart/`: our pure Dart release-filename parser. Inspect its API and parsing coverage before adapting it for Sentorr.
- Check the consuming `pubspec.yaml` to distinguish a published dependency from a local checkout; editing a sibling package alone does not update a published dependency.

## Existing Sentorr references

- Catalog/metadata: `lib/imdb/` and `docs/IMDB/`. Torrent search and resolution: `lib/torrents/`; streaming and downloads: `lib/player/` and `lib/downloads/`. Configuration: `lib/settings/`. Device pairing, sync and peer streaming: `lib/sync/` and `docs/sync/ARCHITECTURE.md`. UI/player behavior: `lib/ui/`. Behavioral examples: `test/`.
- The retired Electron app is available in Git history at commit `b18f176` when historical behavior needs investigation.
- Playback work: consult `tool/codec_lab/README.md` and `tool/codec_lab/VALIDATION.md`, then its Flutter code. This MediaKit prototype covers local-file playback; it does not establish torrent streaming support. Check the recorded native-library findings before making codec compatibility claims.

## Website

- `website/` is the Astro marketing site, deployed to GitHub Pages beside the update feeds. Read `website/AGENTS.md` before changing it; it follows `DESIGN.md`'s tokens and Senpwai's `website/` layout.
- At the first official stable release, change `defaultChannel` in `website/src/pages/download.astro` to `'stable'` so `/download` opens the Stable tab and updates to `/download?channel=stable` without reloading. Keep explicit Nightly links working.

## Multi-agent work

- Agents working in parallel never run the full test suite. Each runs only the test files covering what it changed, plus `flutter analyze`. Put this in every agent's brief.
- The orchestrating session merges one branch at a time and does one full `tool/run_tests.sh` run after each merge. Never run two full suites at once, including across worktrees.

## Tests

- Run everything with `tool/run_tests.sh`, not a bare `flutter test`: it runs many files in one process (`tool/bundle_tests.dart`), which is far faster. Pass files to it to run just those.
- Files share a process, so leave no global state, timers or fixed pointer ids behind. A file that needs its own process says `// Runs alone`; native ones (`native` in the name) always get one.
- Test what would hurt a viewer if it broke: playback, downloads, sync, lost data, matching, being unable to reach a control. Skip tests of animations, colours and exact sizes, of the same page at every size or theme, and of files saved by older versions; the app is pre-release and owes them nothing.

## Misc
- Google Drive backup needs build-time OAuth credentials. Local runs and builds: `flutter run --dart-define-from-file=dart_defines.local.json` (gitignored; keys `GOOGLE_DRIVE_CLIENT_ID`, `GOOGLE_DRIVE_CLIENT_SECRET`). Release workflows read the same names from repo secrets. The Drive option is hidden without them.
- Discord status reads the Discord application ID from the `DISCORD_CLIENT_ID` define (same local file and repo secret); the setting is hidden without it.
- TMDB maps IMDb ids to TMDB ids for TheIntroDB skip timestamps and says which movies form a collection (`lib/collections/`), using the v4 read token in the `TMDB_READ_ACCESS_TOKEN` define (same local file and repo secret); the source and all collection grouping are hidden without it.
- Logging: release builds record `INFO` and above (`lib/shared/log.dart`) to `sentorr.log` and stdout/logcat; `FINE` exists only in debug. Release logs are how field issues get diagnosed, so any failure, refusal or fallback that changes what the user gets (a source rejected, a sync failing, a stream falling back to a torrent) logs at `info` or above with its reason (e.g. the HTTP status), never `fine` or a silent catch. Keep `fine` for per-request timings and traces.
- Keep files thin and focused instead of owning a lot of functionality, break down most things that go over 300 lines into smaller components unless justified.
- When asked to commit use concise clear messages e.g., "Add home page" and no co-authored-by.
- When running the app to test sth run it in hidden mode or sth to avoid it getting in focus and distracting the developer.

