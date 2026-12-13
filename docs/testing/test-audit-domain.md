# Domain and infrastructure test dispositions

Pre-cleanup snapshot of the [complete audit](test-suite-audit.md), 2026-12-13.
[Implemented changes and current test runs](README.md).

Each row records a decision for the entire file. A Trim row preserves all
cases except the exact families named in the linked audit actions. Keep means
the reviewed contracts are distinct enough to retain; it is not a claim of
exhaustive code coverage. Case counts are expanded baseline runner cases,
including explicitly skipped benchmarks. Tool/native exceptions are noted.

| File | Cases | Decision | Reason / surviving coverage |
| --- | ---: | --- | --- |
| [test/app/background_services_test.dart](../../test/app/background_services_test.dart) | 2 | Keep | Independent service shutdown continues after a failure; auto-download stop is a separate registered service path. |
| [test/app/cleanup_test.dart](../../test/app/cleanup_test.dart) | 3 | Keep | Reverse unwinding at every acquisition failure and continuing after cleanup errors protect different resource boundaries. |
| [test/app/first_frame_test.dart](../../test/app/first_frame_test.dart) | 4 | Keep | Platform-specific frame deferral and release on startup failure; startup retry does not assert this native-facing contract. |
| [test/app/settings_reset_test.dart](../../test/app/settings_reset_test.dart) | 4 | Keep | Reset transfers automatic downloads to user ownership, preserves budget, and explains unfinished/over-budget consequences. |
| [test/app/startup_test.dart](../../test/app/startup_test.dart) | 2 | Keep | Retry actually reinitializes and startup surfaces use the saved theme; not covered by frame-deferral tests. |
| [test/backup/android_drive_auth_test.dart](../../test/backup/android_drive_auth_test.dart) | 10 | Keep | Native authorization, noninteractive restore, shared requests, token invalidation, consent cancellation and disconnect races are distinct transitions. |
| [test/backup/bundle_test.dart](../../test/backup/bundle_test.dart) | 6 | Rework Q1 | Populate followed-series data in the normal round-trip fixture; retain history-only/version/strict-record cases because they decode different formats. |
| [test/backup/drive_compatibility_test.dart](../../test/backup/drive_compatibility_test.dart) | 4 | Keep | Canonical snapshot migration and refusal to publish after incompatible or failed reads protect remote data from compaction. |
| [test/backup/drive_test.dart](../../test/backup/drive_test.dart) | 14 | Keep | PKCE/auth generations, revoked tokens, bounded reads and publish-before-compaction are transport/client contracts, not notifier merge duplicates. |
| [test/backup/multi_device_drive_test.dart](../../test/backup/multi_device_drive_test.dart) | 3 | Keep | Concurrent publication through the Drive-shaped store preserves lists, exact durations, tombstones and failed-write retry across devices. |
| [test/backup/restore_retry_test.dart](../../test/backup/restore_retry_test.dart) | 3 | Keep | Each of three repositories must durably retry the same restored state after a failed save; parameterizing domains is appropriate. |
| [test/backup/sign_in_page_test.dart](../../test/backup/sign_in_page_test.dart) | 2 | Keep | Actual outcome HTML and Android-versus-desktop return actions; OAuth client tests do not render these pages. |
| [test/backup/sync_test.dart](../../test/backup/sync_test.dart) | 16 | Keep | Notifier scheduling, dirty-state publication, lifecycle pull/push and coalescing differ from client publication and pure merge laws. |
| [test/backup/watch_backup_test.dart](../../test/backup/watch_backup_test.dart) | 11 | Keep | History-only format, snapshot merge/removal semantics and notifier removal propagation; bundle wrapping does not replace them. |
| [test/discord/activity_test.dart](../../test/discord/activity_test.dart) | 3 | Keep | Episode/movie/paused activity content and progress mapping are app behavior. |
| [test/discord/ipc_test.dart](../../test/discord/ipc_test.dart) | 3 | Keep | Real framed IPC handshake/ping and malformed/oversized-frame refusal; activity formatting does not exercise sockets. |
| [test/following/auto_download_retries_test.dart](../../test/following/auto_download_retries_test.dart) | 2 | Keep | Failed episode requeue and increasing retry delay; cancelled downloads are explicitly excluded. |
| [test/following/auto_downloads_test.dart](../../test/following/auto_downloads_test.dart) | 11 | Keep | Aired-page traversal, review policy, retention, budget retry, holds and live settings are different scheduler contracts. |
| [test/following/follow_test.dart](../../test/following/follow_test.dart) | 1 | Keep | Manual follow starts at the aired position and preserves explicit per-series switches when playback takes over. |
| [test/following/intent_regressions_test.dart](../../test/following/intent_regressions_test.dart) | 8 | Keep | Revocation during planning/listing, stale intent, later episode pages and repeated-series-finale rewatch are distinct asynchronous regressions. |
| [test/following/notifier_test.dart](../../test/following/notifier_test.dart) | 7 | Keep | Progress monotonicity, no-op persistence/revisions, seed behavior and malformed model fields are notifier/model boundaries. |
| [test/following/release_alerts_test.dart](../../test/following/release_alerts_test.dart) | 4 | Keep | Service notification deduplication, revoked permission and muting during lookup differ from pure eligibility rules. |
| [test/following/releases_test.dart](../../test/following/releases_test.dart) | 6 | Keep | Episode/season eligibility and Pacific-day cutoff rules; each date/order input exercises a separate rule. |
| [test/following/snapshot_test.dart](../../test/following/snapshot_test.dart) | 7 | Keep | Merge laws, notification preferences versus device-local auto-download, tombstones and provenance serialization are separate from notifier scheduling. |
| [test/home/continue_rows_test.dart](../../test/home/continue_rows_test.dart) | 3 | Keep | Provider preserves ordering while rows resolve, retains retryable failures and excludes inactive statuses. |
| [test/home/series_updates_test.dart](../../test/home/series_updates_test.dart) | 4 | Keep | Aired-season fallback, recency, caught-up filtering and combined-row deduplication are provider composition rules. |
| [test/imdb/providers_test.dart](../../test/imdb/providers_test.dart) | 3 | Keep | Request sharing and disposal/keep-alive ownership are not repository decoding behavior. |
| [test/imdb/repository_test.dart](../../test/imdb/repository_test.dart) | 11 | Keep | Captured response shapes, pagination request variables, input validation and structured errors cover different API operations. |
| [test/imdb/watchable_titles_test.dart](../../test/imdb/watchable_titles_test.dart) | 11 | Keep | Filtering is verified at each repository endpoint, including empty-page cursor advancement and unsupported direct details. |
| [test/lists/completed_episodes_test.dart](../../test/lists/completed_episodes_test.dart) | 2 | Keep | Complete-series marking traverses all pages past unaired seasons and handles no aired episodes. |
| [test/lists/lists_test.dart](../../test/lists/lists_test.dart) | 10 | Keep | Status transitions, movie rewatch count, tombstones and list backup wrapping differ from season marking and series-finale rewatch. |
| [test/lists/mark_watched_test.dart](../../test/lists/mark_watched_test.dart) | 13 | Keep | Season resets, undo, completion, stale sync and continuation preserve independent season exceptions. |
| [test/lists/removed_viewing_test.dart](../../test/lists/removed_viewing_test.dart) | 5 | Keep | Inactive versus removed records, persistence across restart and synced removals must hide continuation without destroying history. |
| [test/lists/standing_test.dart](../../test/lists/standing_test.dart) | 2 | Keep | Status classification and avoiding refetch for notification-only edits; UI loading tests do not check provider invalidation. |
| [test/lists/tracked_test.dart](../../test/lists/tracked_test.dart) | 2 | Keep | Only Watching series are tracked; seed migration from follows and movie history is a separate initialization path. |
| [test/media/finder_test.dart](../../test/media/finder_test.dart) | 3 | Keep | Source priority distinguishes finished peer files from buffered peer bytes and local cache; lookup concurrency alone cannot prove this ordering. |
| [test/media/source_lookup_test.dart](../../test/media/source_lookup_test.dart) | 3 | Keep | Parallel discovery still respects source precedence, isolates speculative failure and cancels pending work. |
| [test/platform_audit_regression_test.dart](../../test/notifications/service_test.dart) | 4 | Relocate O3 | Move three notification-service cases to notifications/service_test.dart and late tray-initialization disposal to desktop_tray_controller_test.dart; keep all four behaviors. |
| [test/search/notifier_test.dart](../../test/search/notifier_test.dart) | 8 | Keep | Debounce, immediate filters, pagination deduplication, stale response suppression and retry retain separate user-visible behaviors. |
| [test/settings/cache_settings_test.dart](../../test/settings/cache_settings_test.dart) | 2 | Keep | TTL/budget validation and preservation across edits; broad settings round-trip uses different non-default coverage. |
| [test/settings/models_test.dart](../../test/settings/models_test.dart) | 3 | Rework O1 | Own complete non-default AppSettings serialization plus malformed/default cases and relocated pure settings cases; do not treat section coverage as field coverage. |
| [test/settings/network_settings_test.dart](../../test/settings/network_settings_test.dart) | 7 | Trim R5/R6 | Remove weaker legacy-login migration case; preserve credential-save dedup and actual fail-closed engine route tests with the combined invalid input. |
| [test/settings/notifier_test.dart](../../test/settings/notifier_test.dart) | 3 | Keep | Serialized read-modify-write updates, rejected writes and reset/theme preservation are notifier transitions. |
| [test/settings/repository_test.dart](../../test/settings/repository_test.dart) | 5 | Trim R6 | Remove shorter combined invalid-route case after folding its input into network route tests; retain backup scrubbing, rollback, locked keychain and load recovery. |
| [test/settings/skip_settings_test.dart](../../test/settings/skip_settings_test.dart) | 5 | Keep | Source-order migration and unknown/disabled source handling differ from UI ordering and resolver trust precedence. |
| [test/settings/streaming_settings_test.dart](../../test/settings/streaming_settings_test.dart) | 11 | Keep | Defaults, bad/legacy values and preservation across edits cover individual fields absent from the broad settings fixture. |
| [test/shared/application_identity_test.dart](../../test/shared/application_identity_test.dart) | 2 | Keep | Stable/nightly local storage and credential isolation must remain separate despite shared backup compatibility. |
| [test/shared/errors/error_reports_test.dart](../../test/shared/errors/error_reports_test.dart) | 3 | Keep | Pre-listener delivery, duplicate suppression window and report context are distinct logging/reporting contracts. |
| [test/shared/forwarded_log_test.dart](../../test/shared/forwarded_log_test.dart) | 1 | Keep | A real worker isolate forwards logs; ordinary logger assertions cannot exercise that handoff. |
| [test/shared/graphics_cache_test.dart](../../test/shared/graphics_cache_test.dart) | 2 | Keep | Platform method-channel integer budget and other-platform no-op protect the native API boundary. |
| [test/shared/net/cache_test.dart](../../test/shared/net/cache_test.dart) | 8 | Keep | POST-key isolation, GraphQL error rejection, durable cache, TTL/fallback and secret-safe logging are independent cache policies. |
| [test/shared/net/compressed_response_test.dart](../../test/shared/net/compressed_response_test.dart) | 3 | Keep | Split gzip magic, already-decoded HTTP/1 responses and empty/plain responses use different decode paths. |
| [test/shared/net/limits_test.dart](../../test/shared/net/limits_test.dart) | 6 | Keep | Queued cancellation, cache-fallback permit release, retry policy and HTTP/1 fallback protect independent network coordination paths. |
| [test/shared/net/online_test.dart](../../test/shared/net/online_test.dart) | 2 | Keep | Initial connectivity assumption and failed-request-triggered probe exercise probe state rather than reconnection invalidation. |
| [test/shared/net/reconnect_test.dart](../../test/shared/net/reconnect_test.dart) | 4 | Relocate O4 | Keep three reconnect/retry cases; move unrelated image-rendition assertion to an IMDb image test owner. |
| [test/shared/net/response_size_limit_test.dart](../../test/shared/net/response_size_limit_test.dart) | 3 | Keep | Declared and chunked bodies use different cap paths; live/cache/offline response markers are a separate observable contract. |
| [test/shared/net/size_limited_cache_store_test.dart](../../test/shared/net/size_limited_cache_store_test.dart) | 2 | Keep | LRU eviction and runtime budget/unlimited changes differ from cache TTL and image-cache ownership. |
| [test/shared/persistence/image_cache_test.dart](../../test/shared/persistence/image_cache_test.dart) | 3 | Keep | Offline artwork reopening, byte-budget trimming and corrupt-index reconstruction exercise real cache files. |
| [test/shared/persistence/persistence_test.dart](../../test/shared/persistence/persistence_test.dart) | 11 | Keep | JSON/UTF-8 corruption, missing/deleted primaries, coalescing during IO, shared-file stores and later recovery are different failure paths. |
| [test/shared/signed_envelope_test.dart](../../test/shared/signed_envelope_test.dart) | 2 | Keep | Exact signed bytes, wrong key, tampering and invalid signature length protect the shared signature primitive. |
| [test/shared/source_directory/repository_test.dart](../../test/shared/source_directory/repository_test.dart) | 2 | Keep | Accepted signed cache, ETag, rollback, expiry and refresh-failure retention are repository trust/lifecycle policies. |
| [test/shared/source_directory/source_directory_test.dart](../../test/shared/source_directory/source_directory_test.dart) | 3 | Keep | Adapter completeness, endpoint allowlisting, legacy Nyaa defaults and first-refresh use are directory consumption contracts. |
| [test/shared/state_clock_test.dart](../../test/shared/state_clock_test.dart) | 2 | Keep | Empty repositories retain logical high-water marks and reject revisions that could pin or overflow them. |
| [test/skip/chapters_test.dart](../../test/skip/chapters_test.dart) | 4 | Keep | Chapter label recognition, terminal bounds and seek caption lookup cover chapter interpretation, not detector confidence. |
| [test/skip/detection_test.dart](../../test/skip/detection_test.dart) | 2 | Keep | Enabling a source during playback and real synthetic shared-audio matching integrate detection; unit source precedence does not replace this. |
| [test/skip/frames_test.dart](../../test/skip/frames_test.dart) | 6 | Keep | Pixel statistics, temporal confirmation, colored interruptions and forward/backward seeks are different detector transitions. |
| [test/skip/resolve_test.dart](../../test/skip/resolve_test.dart) | 7 | Keep | Source priority, disabled sources and bounded audio/video combination are independent merge rules. |
| [test/skip/store_test.dart](../../test/skip/store_test.dart) | 2 | Keep | Reload persistence and bounded episode/season retention; settings serialization has no stored detection results. |
| [test/smart_downloads/candidates_test.dart](../../test/smart_downloads/candidates_test.dart) | 2 | Keep | Continuation/recommendation priority and skipping determine selection order, independent of reserve accounting. |
| [test/smart_downloads/controller_test.dart](../../test/smart_downloads/controller_test.dart) | 12 | Keep | Playback/network/off/history gates, dynamic targets, eviction/ownership and retry/backoff cover different service transitions. |
| [test/smart_downloads/dismissals_test.dart](../../test/smart_downloads/dismissals_test.dart) | 6 | Keep | First-load races, capacity/order, durable merge and transport wrapping protect dismissal propagation. |
| [test/smart_downloads/reserve_test.dart](../../test/smart_downloads/reserve_test.dart) | 5 | Keep | Ready/pending time, partial-watch remainder and failed/watched replacement bookkeeping determine the budget target. |
| [test/titles/pick_up_test.dart](../../test/titles/pick_up_test.dart) | 17 | Keep | Continuation combines followed/history/local state, stale lookup handling and cache invalidation; button/action tests exercise different consumers. |
| [test/torrents/batch_resolution_test.dart](../../test/torrents/batch_resolution_test.dart) | 21 | Keep | Season/series packs compete under eligibility, language/size restrictions and ended-series intent; episode fallback is a different path. |
| [test/torrents/filters_test.dart](../../test/torrents/filters_test.dart) | 4 | Keep | Independent dimensions, sort tie behavior and clear/count semantics are picker policy rather than resolver eligibility. |
| [test/torrents/match_test.dart](../../test/torrents/match_test.dart) | 5 | Keep | Exact/close/miss and user-facing compromise reasons are presentation of resolution, not ranking itself. |
| [test/torrents/metadata_fetcher_test.dart](../../test/torrents/metadata_fetcher_test.dart) | 10 | Keep | Provider/mirror identity, bounded streaming, cancellation and SSRF/redirect refusal protect acquisition before native ingestion. |
| [test/torrents/nyaa_test.dart](../../test/torrents/nyaa_test.dart) | 6 | Keep | Captured HTML, conditional media intent, explicit numbering and cross-instance request permits are Nyaa-specific. |
| [test/torrents/parsing_test.dart](../../test/torrents/parsing_test.dart) | 18 | Keep | Magnet/hash/input safety and title/language/year grammar variants have distinct semantics; numeric-title examples also distinguish punctuation inputs. |
| [test/torrents/ranking_test.dart](../../test/torrents/ranking_test.dart) | 14 | Keep | Size/swarm tradeoffs, diminishing returns, quality preference and rejection reasons exercise independent ranking policies. |
| [test/torrents/release_metadata_test.dart](../../test/torrents/release_metadata_test.dart) | 4 | Keep | Direct Anitomy adapter output is distinct from matching decisions; colon-bearing numeric titles and wrong-year negative case are not the same input as parsing tests. |
| [test/torrents/release_traits_test.dart](../../test/torrents/release_traits_test.dart) | 4 | Keep | Codec/HDR/origin/remux/camera token boundaries are display metadata, separate from identity matching. |
| [test/torrents/resolver_test.dart](../../test/torrents/resolver_test.dart) | 10 | Keep | Hard filters, deterministic scores, partial provider success and bounded fallback/cancellation coordinate lower-level ranking and search. |
| [test/torrents/show_matching_test.dart](../../test/torrents/show_matching_test.dart) | 36 | Keep | The table covers distinct filename grammars and ambiguous multi-episode/series boundaries; do not collapse it to one typical release. |
| [test/torrents/show_resolution_test.dart](../../test/torrents/show_resolution_test.dart) | 9 | Keep | Full adapter path, query variants, retry bounds, cancellation and provider-failure diagnostics are integration of matching/search. |
| [test/torrents/sources_test.dart](../../test/torrents/sources_test.dart) | 20 | Keep | Captured adapter payloads, malformed-row isolation, hash deduplication, stale cache and provider cancellation differ from generic resolver tests. |
| [test/updates/models_test.dart](../../test/updates/models_test.dart) | 19 | Keep | Artifact/manifest validation, platform/channel selection and explicit clearing of stale state protect separate public model contracts. |
| [test/updates/restore_test.dart](../../test/updates/restore_test.dart) | 1 | Keep | Restoration trusts only an owned verified artifact and ignores saved external paths; initial download verification is another entry point. |
| [test/updates/transfer_test.dart](../../test/updates/transfer_test.dart) | 5 | Keep | Hash/size verification, oversize-versus-cancellation semantics, cleanup and path containment protect the installation artifact. |
| [test/watching/history_test.dart](../../test/watching/history_test.dart) | 10 | Keep | History retention, sampled progress, torrent resume identity, episode ordering and persisted next-episode invalidation are distinct history paths. |
| [test/watching/revision_validity_test.dart](../../test/watching/revision_validity_test.dart) | 3 | Keep | Each watch/list/follow decoder has its own validation boundary; shared clock rejection does not prove every decoder uses it. |
| [test/watching/title_codec_test.dart](../../test/watching/title_codec_test.dart) | 1 | Keep | Malformed optional poster dimensions must preserve title/artwork; repository and history tests use different payloads. |

Files reviewed in this ledger: **92**.
