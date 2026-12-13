# Playback, download and integrity test dispositions

Pre-cleanup snapshot of the [complete audit](test-suite-audit.md), 2026-12-13.
[Implemented changes and current test runs](README.md).

Each row records a decision for the entire file. A Trim row preserves all
cases except the exact families named in the linked audit actions. Keep means
the reviewed contracts are distinct enough to retain; it is not a claim of
exhaustive code coverage. Case counts are expanded baseline runner cases,
including explicitly skipped benchmarks. Tool/native exceptions are noted.

| File | Cases | Decision | Reason / surviving coverage |
| --- | ---: | --- | --- |
| [test/downloads/background_queue_test.dart](../../test/downloads/background_queue_test.dart) | 6 | Keep | Foreground/background priority, holds, promotion and persisted flags are queue scheduling contracts. |
| [test/downloads/completion_commands_test.dart](../../test/downloads/completion_commands_test.dart) | 3 | Keep | Pause/cancel/other commands during pending verification protect nonblocking control and late-result invalidation. |
| [test/downloads/failure_recovery_test.dart](../../test/downloads/failure_recovery_test.dart) | 6 | Keep | Record/envelope recovery, failed enqueue, missing files and failed deletion retain different state/durability guarantees. |
| [test/downloads/lifecycle_test.dart](../../test/downloads/lifecycle_test.dart) | 8 | Keep | Late add/metadata attempts must not mutate resumed owners; disposal/cancel/retry/engine-exit cases exercise distinct races. |
| [test/downloads/native_engine_test.dart](../../test/downloads/native_engine_test.dart) | 5 | Keep | Real renamed bytes, season preparation, stream/download co-ownership and paused file priorities validate native integration. |
| [test/downloads/progress_summary_test.dart](../../test/downloads/progress_summary_test.dart) | 7 | Keep | Single/aggregate, preparing, seeding-only and held states produce different notification summaries. |
| [test/downloads/queue_test.dart](../../test/downloads/queue_test.dart) | 28 | Keep | Slots, seeding policy, restoration, verification, pack commands and tick coalescing are distinct queue contracts; file size alone is not evidence of redundancy. |
| [test/downloads/release_and_restore_test.dart](../../test/downloads/release_and_restore_test.dart) | 7 | Keep | Failed restore preservation, release retry, cancelled enqueue and pack-wide verification/rename boundaries supplement core queue cases. |
| [test/downloads/sharing_progress_test.dart](../../test/downloads/sharing_progress_test.dart) | 4 | Keep | Progress while hashing, per-owner upload baseline, recheck seeding and deleted-file failure are separate transitions. |
| [test/integration/download_recovery_test.dart](../../test/integration/download_recovery_test.dart) | 1 | Keep | Real damaged media traverses decoder error, verification UI, native repair and resumed playback with exact repaired bytes. |
| [test/integration/peer_copy_validation_test.dart](../../test/integration/peer_copy_validation_test.dart) | 4 | Keep | Paired HTTPS copy plus online/offline integrity policy is a separate complete path from local download recovery. |
| [test/library/budget_test.dart](../../test/library/budget_test.dart) | 12 | Keep | Manual/smart ownership priorities, cancellable holds/questions and changing budgets protect eviction decisions and races. |
| [test/library/download_alerts_test.dart](../../test/library/download_alerts_test.dart) | 1 | Keep | A retried failed job must produce a new completion alert; queue completion alone does not exercise notification deduplication. |
| [test/library/download_review_test.dart](../../test/library/download_review_test.dart) | 12 | Keep | Speculative search reuse, season queueing, explicit review decisions, pack misses and concurrent confirmations are planner/review behavior. |
| [test/library/file_damage_test.dart](../../test/library/file_damage_test.dart) | 1 | Keep | Header heuristics distinguish known missing containers from unknown decoder failures; piece hashing detects different damage. |
| [test/library/integrity_audit_test.dart](../../test/library/integrity_audit_test.dart) | 2 | Keep | Background audit runs once and excludes queue-verified downloads; verdict classification does not schedule audits. |
| [test/library/integrity_guard_test.dart](../../test/library/integrity_guard_test.dart) | 4 | Keep | Verifier network policy, in-use exclusion, hostile resume paths and file replacement prevent unsafe verification/recovery. |
| [test/library/integrity_native_test.dart](../../test/library/integrity_native_test.dart) | 2 | Keep | Real resume rename handling and interior/boundary-piece damage cannot be established by fake verdict tests. |
| [test/library/integrity_offline_test.dart](../../test/library/integrity_offline_test.dart) | 3 | Keep | Metadata rebuilt from saved resume state permits true offline verification and later detects damage. |
| [test/library/integrity_result_test.dart](../../test/library/integrity_result_test.dart) | 5 | Keep | Valid/damaged/inconclusive/unavailable classification has distinct upstream causes and must retain all rows. |
| [test/library/library_test.dart](../../test/library/library_test.dart) | 9 | Keep | Layout/path sanitization, metadata persistence, malformed records and offline status mapping are library model/repository contracts. |
| [test/library/offline_warmup_test.dart](../../test/library/offline_warmup_test.dart) | 1 | Keep | A title added during the first warmup must be included in the following drain; generic provider caching does not cover it. |
| [test/library/planner_native_test.dart](../../test/library/planner_native_test.dart) | 3 | Keep | Search/cache/stream save paths integrate file naming, exact native bytes, local serving and later removal. |
| [test/library/removal_test.dart](../../test/library/removal_test.dart) | 4 | Keep | Deletion waits for hashing/streams, retains state on release refusal and only cancels orphaned jobs. |
| [test/library/repository_test.dart](../../test/library/repository_test.dart) | 1 | Keep | Valid JSON with an invalid library envelope must recover backup; store-level malformed JSON tests do not invoke domain validation. |
| [test/player/audio_tracks_test.dart](../../test/player/audio_tracks_test.dart) | 1 | Keep | Late language availability, manual choice and reset are audio-selection behavior; changing the default mid-item is covered separately. |
| [test/player/buffering_native_test.dart](../../test/player/buffering_native_test.dart) | 1 | Keep | Real mpv paused seek remains buffering until delayed bytes arrive; fake signals cannot verify this native behavior. |
| [test/player/buffering_test.dart](../../test/player/buffering_test.dart) | 2 | Keep | Paused seek/frame readiness, conflicting cache signals and frame-step exceptions are distinct buffering transitions. |
| [test/player/cache_ranges_test.dart](../../test/player/cache_ranges_test.dart) | 4 | Keep | Native cache parsing/gaps, eviction, indexed override and in-flight sampling invalidation differ from byte-to-time index calculation. |
| [test/player/diagnostics_test.dart](../../test/player/diagnostics_test.dart) | 5 | Keep | Source-scoped counters, stale reads, unsupported properties, disposal and failed engine readouts retain different diagnostics behavior. |
| [test/player/file_choice_test.dart](../../test/player/file_choice_test.dart) | 11 | Keep | Movies, episode/season/series packs, nested numbering and sample/combined-episode exclusions require separate selection inputs. |
| [test/player/focus_playback_test.dart](../../test/player/focus_playback_test.dart) | 4 | Rework Q2 | Retain all four lifecycle transitions; remove unsupported pop-out claim from disabled-behavior test name because no pop-out is constructed. |
| [test/player/handoff_caption_test.dart](../../test/player/handoff_caption_test.dart) | 2 | Keep | Latin-1 decoding and missing/oversized subtitle-file fallback differ from caption preference transfer. |
| [test/player/handoff_settings_test.dart](../../test/player/handoff_settings_test.dart) | 6 | Keep | Transferred controls, current native IDs, receiver metadata matching and external caption text are handoff contracts. |
| [test/player/launch_test.dart](../../test/player/launch_test.dart) | 12 | Keep | Prefetch reuse/cancellation, review policy, saved torrent resume, series queue and superseded launch are notifier-level orchestration. |
| [test/player/lifecycle_test.dart](../../test/player/lifecycle_test.dart) | 1 | Keep | Shutdown must await player cleanup already initiated by UI disposal, without starting it twice. |
| [test/player/live_buffer_settings_test.dart](../../test/player/live_buffer_settings_test.dart) | 2 | Keep | Active paused prefetch updates and engine/mpv timeout relationship; serialization and native property application are separate layers. |
| [test/player/live_buffers_native_test.dart](../../test/player/live_buffers_native_test.dart) | 1 | Keep | Real mpv ordered property edits on an open paused player must match the latest settings. |
| [test/player/next_warmup_test.dart](../../test/player/next_warmup_test.dart) | 9 | Keep | Early discovery versus late download, target/session changes, local sources and disposal protect speculative ownership. |
| [test/player/offline_queue_test.dart](../../test/player/offline_queue_test.dart) | 3 | Keep | Builds and advances only downloaded episodes; missing offline content must preserve launch failure. |
| [test/player/parked_stream_test.dart](../../test/player/parked_stream_test.dart) | 5 | Keep | Expiry, claim, replacement cleanup failure and shutdown drain own real timer/resource lifetime semantics. |
| [test/player/peer_recovery_test.dart](../../test/player/peer_recovery_test.dart) | 8 | Keep | Reconnect/fallback at saved position, updated pause/caption intent, replacement and bounded hung retries are different recovery paths. |
| [test/player/playback_defaults_test.dart](../../test/player/playback_defaults_test.dart) | 6 | Keep | Defaults are captured per item and saved IDs need matching metadata; audio and subtitle implementations are separate. |
| [test/player/playback_events_test.dart](../../test/player/playback_events_test.dart) | 5 | Keep | Open/seek/stall timing and bounded retention are event-schema behavior, not stats serialization. |
| [test/player/playback_preferences_test.dart](../../test/player/playback_preferences_test.dart) | 7 | Keep | Missing/reused IDs, sidecar filename identity, per-item Off and controller/disk recreation test durable playback intent. |
| [test/player/prepared_stream_native_test.dart](../../test/player/prepared_stream_native_test.dart) | 1 | Keep | Native prewarming transfers the same HTTP endpoint; fake-engine acquisition counts cannot prove retained verified bytes. |
| [test/player/prepared_stream_test.dart](../../test/player/prepared_stream_test.dart) | 6 | Keep | Claim/cancel/unfinished preparation and superseded parked resume have different ownership races. |
| [test/player/preview_availability_test.dart](../../test/player/preview_availability_test.dart) | 1 | Keep | Unknown versus absent indexed coverage, exclusive end boundaries and local files determine preview permission. |
| [test/player/preview_controller_test.dart](../../test/player/preview_controller_test.dart) | 8 | Keep | Debounce/buckets, stale work, busy retry, failure retention, stats and decoder eviction are distinct controller transitions. |
| [test/player/preview_native_audit_test.dart](../../tool/preview_audit/preview_benchmark_test.dart) | 2 | Relocate O5 | Move both opt-in benchmarks to tool/preview_audit/preview_benchmark_test.dart with explicit invocation; preserve matrices and artifact output. |
| [test/player/progress_tracker_test.dart](../../test/player/progress_tracker_test.dart) | 10 | Keep | Pause/seek/switch/teardown durability, no-op writes and failed-save retry are progress ownership transitions. |
| [test/player/queue_builder_test.dart](../../test/player/queue_builder_test.dart) | 2 | Keep | Late-season continuation and bounded initial pagination impose different queue-building constraints. |
| [test/player/recovery_test.dart](../../test/player/recovery_test.dart) | 4 | Keep | Persisted exact item/position, flush, explicit clear and malformed startup checkpoint differ from live progress tracking. |
| [test/player/session_race_test.dart](../../test/player/session_race_test.dart) | 7 | Keep | Next/Previous/prefetch coalescing, stale session results and recovery autoplay/peer intent belong to session orchestration. |
| [test/player/shared_torrent_cache_test.dart](../../test/player/shared_torrent_cache_test.dart) | 10 | Keep | Saved sibling ownership, shared journals, promotion, lease-aware eviction and racing native owners differ from dedicated cache directories. |
| [test/player/sleep_timer_test.dart](../../test/player/sleep_timer_test.dart) | 2 | Keep | Timer lifetime survives settings closure and suppresses later autoplay until explicit Play. |
| [test/player/stats_recording_test.dart](../../test/player/stats_recording_test.dart) | 6 | Keep | Typed values, segment boundaries, event schema, sample limits and valid empty exports are externally consumed diagnostics behavior. |
| [test/player/subtitle_files_test.dart](../../test/player/subtitle_files_test.dart) | 3 | Keep | Sidecar discovery distinguishes format/size, requested episode and ambiguous multi-movie naming. |
| [test/player/subtitles_native_test.dart](../../test/player/subtitles_native_test.dart) | 1 | Keep | Real torrent sidecar bytes finish while video remains partial; rendering selection tests cannot prove scheduling/read completion. |
| [test/player/subtitles_playback_native_test.dart](../../test/player/subtitles_playback_native_test.dart) | 1 | Keep | Real mpv caption Off/On retains packet cache and imported track IDs without refresh seeks. |
| [test/player/subtitles_test.dart](../../test/player/subtitles_test.dart) | 18 | Keep | Manual Off races, late discovery/download/attach, per-item reset and unsafe paths exercise distinct caption states. |
| [test/player/torrent_cache_test.dart](../../test/player/torrent_cache_test.dart) | 15 | Keep | Dedicated cache LRU/reservation, cap changes, live leases, failed deletion and restart differ from shared Downloads-folder retention. |
| [test/player/torrent_lookup_test.dart](../../test/player/torrent_lookup_test.dart) | 7 | Relocate O1 | Move JSON/default/bad-value case to settings/torrent_settings_test.dart; keep query identity and preference mapping, including disabled batch mapping. |
| [test/player/torrent_playback_failover_test.dart](../../test/player/torrent_playback_failover_test.dart) | 3 | Rework R4 | Own consolidated full-disk case and absorb engine-release assertion; keep cached fallback and hung native stop cases. |
| [test/player/torrent_playback_test.dart](../../test/player/torrent_playback_test.dart) | 29 | Trim R4 | Remove overlapping full-disk case only after transfer to failover owner; retain worker, peer, focus, renderer, delayed seek/error and parked-resume races. |

Files reviewed in this ledger: **65**.
