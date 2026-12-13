# Sync, torrent engine and tool test dispositions

Pre-cleanup snapshot of the [complete audit](test-suite-audit.md), 2026-12-13.
[Implemented changes and current test runs](README.md).

Each row records a decision for the entire file. A Trim row preserves all
cases except the exact families named in the linked audit actions. Keep means
the reviewed contracts are distinct enough to retain; it is not a claim of
exhaustive code coverage. Case counts are expanded baseline runner cases,
including explicitly skipped benchmarks. Tool/native exceptions are noted.

| File | Cases | Decision | Reason / surviving coverage |
| --- | ---: | --- | --- |
| [macos/RunnerTests/RunnerTests.swift](../../macos/RunnerTests/RunnerTests.swift) | 1 empty | Remove D1 | Remove empty generated testExample method: no assertions or app behavior. Retain runner target scaffolding; no current CI runtime saving. |
| [packages/torrent_stream/test/buffer_ahead_test.dart](../../packages/torrent_stream/test/buffer_ahead_test.dart) | 3 | Keep | Time-scaled, bounded/unlimited and no-duration windows affect active native prefetch ranges. |
| [packages/torrent_stream/test/cancellation_test.dart](../../packages/torrent_stream/test/cancellation_test.dart) | 1 | Keep | A cancelled wait must still observe a pending socket-flush error; HTTP client disconnect tests exercise another layer. |
| [packages/torrent_stream/test/container_index_native_test.dart](../../packages/torrent_stream/test/container_index_native_test.dart) | 5 | Keep | Every supported container crosses the worker/session serialization boundary; pure parser cases cannot prove publication. |
| [packages/torrent_stream/test/container_index_test.dart](../../packages/torrent_stream/test/container_index_test.dart) | 10 | Keep | Sparse read bounds, real video/audio dependencies, malformed headers, MP4 edits and metadata limits are distinct parser contracts. |
| [packages/torrent_stream/test/container_variants_test.dart](../../packages/torrent_stream/test/container_variants_test.dart) | 3 | Keep | Legacy MOV, AVI offset conventions and Opus preroll require different parser branches and fixtures. |
| [packages/torrent_stream/test/diagnose_native_test.dart](../../packages/torrent_stream/test/diagnose_native_test.dart) | 1 | Keep | Diagnosis is JSON-safe and crosses native worker/session with real piece/request information. |
| [packages/torrent_stream/test/diagnostics_test.dart](../../packages/torrent_stream/test/diagnostics_test.dart) | 5 | Keep | Read wait accounting, startup timing, windows, HTTP history and redacted peer descriptions are local diagnostic schemas. |
| [packages/torrent_stream/test/download_performance_test.dart](../../packages/torrent_stream/test/download_performance_test.dart) | 5 | Keep | Operation coalescing/no-op work, acknowledgement races and metadata cache isolation/eviction assert concrete operation counts, not a benchmark. |
| [packages/torrent_stream/test/downloaded_ranges_native_test.dart](../../packages/torrent_stream/test/downloaded_ranges_native_test.dart) | 1 | Keep | A real sparse tail becomes public stream availability without filling the unknown gap. |
| [packages/torrent_stream/test/downloaded_ranges_test.dart](../../packages/torrent_stream/test/downloaded_ranges_test.dart) | 4 | Keep | Map boundaries, invalidation, bounded native calls and bulk maps test projection and work limits, not media indexing. |
| [packages/torrent_stream/test/engine_test.dart](../../packages/torrent_stream/test/engine_test.dart) | 10 | Keep | Native ownership/promotion/rename/concurrent add and mismatch rejection protect shared storage independent of app queue logic. |
| [packages/torrent_stream/test/file_ranges_native_test.dart](../../packages/torrent_stream/test/file_ranges_native_test.dart) | 2 | Keep | Real large pieces/storage moves and unaligned multi-file boundaries validate exact file bytes through native handling. |
| [packages/torrent_stream/test/file_ranges_test.dart](../../packages/torrent_stream/test/file_ranges_test.dart) | 3 | Keep | Truncation refusal, waiting for storage moves and queued cancellation/failure use different file IO paths. |
| [packages/torrent_stream/test/lifecycle_test.dart](../../packages/torrent_stream/test/lifecycle_test.dart) | 4 | Keep | Multiple sessions, blocked reads, paused listeners and dead worker close each expose separate resource ownership failures. |
| [packages/torrent_stream/test/media_indexing_test.dart](../../packages/torrent_stream/test/media_indexing_test.dart) | 2 | Keep | Progress-gated retry and close-cancel behavior wrap a parser; parser success cases do not exercise task lifetime. |
| [packages/torrent_stream/test/media_server_test.dart](../../packages/torrent_stream/test/media_server_test.dart) | 12 | Keep | Preview isolation, listener close race, range/status bytes, progressive chunks and reset/disconnect cleanup are distinct HTTP contracts. |
| [packages/torrent_stream/test/piece_readable_test.dart](../../packages/torrent_stream/test/piece_readable_test.dart) | 1 | Keep | Native have-piece/hash state is insufficient while disk writes remain pending; per-piece readability feeds a different API than per-file totals. |
| [packages/torrent_stream/test/piece_scheduler_test.dart](../../packages/torrent_stream/test/piece_scheduler_test.dart) | 7 | Keep | Prefetch versus urgent readers, sidecars, seek deadlines, no-op demands and cancellation change different priority consumers. |
| [packages/torrent_stream/test/readable_bytes_test.dart](../../packages/torrent_stream/test/readable_bytes_test.dart) | 2 | Keep | Per-file readable totals account for pending writes and already-unverified pieces; piece readability alone does not test byte aggregation. |
| [packages/torrent_stream/test/restart_test.dart](../../packages/torrent_stream/test/restart_test.dart) | 3 | Keep | Current cache, legacy partfile and damaged legacy state have distinct migrations; slow cases are not duplicates. |
| [packages/torrent_stream/test/resume_buffer_test.dart](../../packages/torrent_stream/test/resume_buffer_test.dart) | 4 | Keep | Growing/shrinking native buffers, failed reads and bounded retries protect FFI buffer ownership. |
| [packages/torrent_stream/test/route_test.dart](../../packages/torrent_stream/test/route_test.dart) | 2 | Keep | Actual native proxy/interface configuration and clearing/auth variants are distinct from settings decoding. |
| [packages/torrent_stream/test/session_test.dart](../../packages/torrent_stream/test/session_test.dart) | 2 | Keep | Public endpoint integrates exact ranges, paused-seed recovery and owned cleanup; retain its negative/non-destructive assertions. |
| [packages/torrent_stream/test/sidecar_fetch_native_test.dart](../../packages/torrent_stream/test/sidecar_fetch_native_test.dart) | 1 | Keep | Real fetched sidecar bytes are readable, journaled and evictable in shared storage; UI attachment cannot establish native ownership. |
| [packages/torrent_stream/test/snapshot_publication_test.dart](../../packages/torrent_stream/test/snapshot_publication_test.dart) | 3 | Keep | No-op snapshot identity versus changed observable state prevents dropped publications and excess work. |
| [packages/torrent_stream/test/stream_cleanup_native_test.dart](../../packages/torrent_stream/test/stream_cleanup_native_test.dart) | 1 | Keep | Promoted season-pack siblings survive until explicit cache eviction; normal stream closure uses different storage ownership. |
| [packages/torrent_stream/test/stream_files_test.dart](../../packages/torrent_stream/test/stream_files_test.dart) | 5 | Keep | Persisted stream-file journals invalidate resume data before deletion, preserve saved siblings and reject escaping paths. |
| [packages/torrent_stream/test/telemetry_test.dart](../../packages/torrent_stream/test/telemetry_test.dart) | 1 | Keep | Closing clears live rates/peers but preserves immutable byte and indexed coverage totals. |
| [packages/torrent_stream/test/torrent_bytes_test.dart](../../packages/torrent_stream/test/torrent_bytes_test.dart) | 9 | Keep | Preview isolation, immutable borrowing, bounded range reads, cancellation and prefetch readiness protect data/scheduling APIs. |
| [packages/torrent_stream/test/tracker_policy_test.dart](../../packages/torrent_stream/test/tracker_policy_test.dart) | 3 | Keep | Bencoded private flag and provider/default tracker rules must not leak private torrents to default discovery. |
| [test/sync/buffered_lease_test.dart](../../test/sync/buffered_lease_test.dart) | 1 | Keep | Same torrent with a new offered file/version must obtain a fresh lease; old-lease success is not sufficient. |
| [test/sync/buffered_revocation_test.dart](../../test/sync/buffered_revocation_test.dart) | 2 | Keep | Revocation before relay startup and during buffered streaming are separate authorization checkpoints. |
| [test/sync/buffered_stream_lifecycle_test.dart](../../test/sync/buffered_stream_lifecycle_test.dart) | 2 | Keep | Remote owner reuses engine without repeated indexing/warming and can close during open. |
| [test/sync/buffered_stream_native_test.dart](../../test/sync/buffered_stream_native_test.dart) | 4 | Keep | Paused/running local owner and online/offline seed combinations establish partial verified-byte service after local close. |
| [test/sync/compatibility_test.dart](../../test/sync/compatibility_test.dart) | 3 | Keep | Local compatibility primitive rejects missing/unknown format declarations independent of HTTP negotiation. |
| [test/sync/continuity_test.dart](../../test/sync/continuity_test.dart) | 16 | Keep | Transaction idempotence, prepare-before-pause, stale session, lost acknowledgement, revocation and caption transport protect handoff atomicity. |
| [test/sync/coordinator_test.dart](../../test/sync/coordinator_test.dart) | 7 | Keep | Per-peer coalescing, deadline preservation, invalidation and failure recovery differ from transport and backup scheduling. |
| [test/sync/copy_offer_test.dart](../../test/sync/copy_offer_test.dart) | 5 | Keep | Selection/first-device precedence, episode-run labels and empty/movie offers are copy prompt domain data. |
| [test/sync/copy_replacement_test.dart](../../test/sync/copy_replacement_test.dart) | 1 | Keep | A cancelled older copy must not consume its replacement; same-item generations differ from normal resume. |
| [test/sync/copy_robustness_test.dart](../../test/sync/copy_robustness_test.dart) | 7 | Keep | Stalls, duplicate starts, budget cancellation, excess bytes and obsolete offers preserve copy queue/file invariants. |
| [test/sync/copy_test.dart](../../test/sync/copy_test.dart) | 6 | Keep | Actual partial resume/source replacement, advertisement invalidation and automatic/smart provenance protect peer-copy behavior. |
| [test/sync/discovery_test.dart](../../test/sync/discovery_test.dart) | 1 | Keep | Late loss of an old mDNS name must not remove the renamed peer; network pairing tests do not simulate this discovery ordering. |
| [test/sync/dormant_cache_native_test.dart](../../test/sync/dormant_cache_native_test.dart) | 2 | Keep | Closed complete/partial caches serve verified bytes without their seed and remain safe under copy/eviction ownership. |
| [test/sync/exchange_test.dart](../../test/sync/exchange_test.dart) | 1 | Keep | Whole incoming exchange validation precedes applying records; individual decoder tests do not prove atomicity. |
| [test/sync/media_proxy_cancellation_test.dart](../../test/sync/media_proxy_cancellation_test.dart) | 1 | Keep | Awaiting upstream release with a timeout is the assertion: disconnect must release authenticated transport even without an expect call. |
| [test/sync/media_proxy_failure_test.dart](../../test/sync/media_proxy_failure_test.dart) | 3 | Keep | Resumption refusal, HTTP 416 metadata and overflowing range parsing cover different proxy failure paths. |
| [test/sync/media_relay_recovery_test.dart](../../test/sync/media_relay_recovery_test.dart) | 3 | Keep | Mid-range resume must produce exact nonduplicated bytes, reject substituted ranges and bound unreachable-source retries. |
| [test/sync/media_revocation_test.dart](../../test/sync/media_revocation_test.dart) | 3 | Keep | Finished-file authorization is checked during asynchronous file lookup and while sending; buffered media uses a different handler. |
| [test/sync/pairing_persistence_test.dart](../../test/sync/pairing_persistence_test.dart) | 2 | Keep | Concurrent durable edits preserve all peers and failed save refuses authenticated access. |
| [test/sync/pairing_test.dart](../../test/sync/pairing_test.dart) | 4 | Keep | Real two-party confirm/reject/closed/backout paths establish durable pairing and initial sync. |
| [test/sync/peer_connection_pool_test.dart](../../test/sync/peer_connection_pool_test.dart) | 1 | Keep | Consumed cancellable TLS requests reuse connections; cancellation and new connection behavior are measured at sockets. |
| [test/sync/peer_media_edge_test.dart](../../test/sync/peer_media_edge_test.dart) | 2 | Keep | Finished-file version/device identity and empty buffered offers affect lookup/equality separately from transfer. |
| [test/sync/peer_playback_test.dart](../../test/sync/peer_playback_test.dart) | 1 | Keep | Lookup can recover offline peers, validates current files and excludes failed sources before selection. |
| [test/sync/peers_race_test.dart](../../test/sync/peers_race_test.dart) | 13 | Keep | Stale polls/exchanges cannot resurrect unpaired/incompatible data; atomic merges and nonpostponed deadlines are independent races. |
| [test/sync/protocol_test.dart](../../test/sync/protocol_test.dart) | 8 | Keep | Pairing commitments, byte range grammar, identity serialization and address validation are distinct protocol primitives. |
| [test/sync/served_files_test.dart](../../test/sync/served_files_test.dart) | 2 | Keep | Reference-counted active readers protect file deletion; serving flags must also span a real HTTP body. |
| [test/sync/service_lifecycle_test.dart](../../test/sync/service_lifecycle_test.dart) | 1 | Keep | Close drains a pending bind and is idempotent; media-server lifecycle is another listener/owner. |
| [test/sync/shared_downloads_test.dart](../../test/sync/shared_downloads_test.dart) | 3 | Keep | Buffered/copyable separation, revision stability and live download serialization must survive actual peer exchange. |
| [test/sync/state_merge_test.dart](../../test/sync/state_merge_test.dart) | 8 | Keep | Commutativity, deletion ordering, local future clocks, three-device regrouping and persisted high-water marks protect convergence. |
| [test/sync/transport_test.dart](../../test/sync/transport_test.dart) | 10 | Keep | Pinned TLS, handshake compatibility, legacy probing, unauthenticated callers and served file ranges are endpoint contracts. |
| [test/sync/trust_boundary_test.dart](../../test/sync/trust_boundary_test.dart) | 9 | Keep | Revocation before durable removal, failed pairing persistence, address/certificate/body limits and late timeout refusal are security boundaries. |
| [tool/codec_lab/macos/RunnerTests/RunnerTests.swift](../../tool/codec_lab/macos/RunnerTests/RunnerTests.swift) | 1 empty | Remove D1 | Remove empty generated testExample method: no assertions or app behavior. Retain runner target scaffolding; no current CI runtime saving. |
| [tool/release/tests/test_nightly.py](../../tool/release/tests/test_nightly.py) | 2 | Keep | Two real release-script regressions protect appcast preservation and scratch-checkout branding/identity/assets; generated-file existence is meaningful here. |
| [tool/streaming_lab/macos/RunnerTests/RunnerTests.swift](../../tool/streaming_lab/macos/RunnerTests/RunnerTests.swift) | 1 empty | Remove D1 | Remove empty generated testExample method: no assertions or app behavior. Retain runner target scaffolding; no current CI runtime saving. |
| [tool/streaming_lab/test/media_server_test.dart](../../tool/streaming_lab/test/media_server_test.dart) | 7* | Keep | Seven HTTP regressions target a separate lab implementation still imported by the streaming lab. Keep while that tool exists; no production CI saving follows from deleting them. |

Files reviewed in this ledger: **66**.

*The lab has seven declared cases. Its runner failed before executing tests
because its local package configuration is absent; this is a setup failure,
not a redundant-test finding. Swift rows are empty method declarations, not
behavioral coverage. Both Python tests passed with an isolated Pillow dependency.
