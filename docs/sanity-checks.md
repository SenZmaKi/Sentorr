# Verification checklist

Choose checks for the changed behavior. CI's complete commands live in
[ci.yml](../.github/workflows/ci.yml); diagnostic tools document their own native
prerequisites and platform limits.

## Automated checks

From the repository root:

```sh
flutter pub get
dart format --output=none --set-exit-if-changed lib test packages/torrent_stream/lib packages/torrent_stream/test source-directory/signer/bin
flutter analyze --no-pub
flutter test --no-pub --concurrency=1
```

For engine changes, also run `dart pub get`, `dart analyze` and
`dart test --concurrency=1` from `packages/torrent_stream/`. For source-directory
signer changes, run `dart pub get` and `dart analyze` from
`source-directory/signer/`.

Check the final test summary and skips, not just the exit code. Native tests
may skip without their required libraries. Standalone labs are excluded from
root analysis and need their own checks when changed.

## Failure cases by area

| Area | What to exercise | Starting coverage |
| --- | --- | --- |
| Persistence and lifecycle | Missing/corrupt primary, backup recovery, failed writes, partial startup, cleanup after a failed checkpoint | `test/shared/persistence/`, `test/app/` |
| Torrent engine | Exact ranges, ownership/storage moves, cancellation, worker failure, cleanup | `packages/torrent_stream/test/` |
| Player | Close or switch during loading, seek/pause, buffering, stale results, recovery | `test/player/`, [hidden native checks](../tool/player/README.md) |
| Downloads and library | Restore, pause/cancel during verification, retries, disk errors, integrity and budgets | `test/downloads/`, `test/library/`, [integration checks](testing/download-integrity.md) |
| Discovery | Wrong identity, malformed responses, partial provider failure, cancellation, bounded fallback | `test/torrents/`, [opt-in provider probes](../tool/torrent_sources/README.md) |
| User state | Concurrent edits, removals, merge order, stale automatic actions | `test/watching/`, `test/following/`, `test/lists/` |
| Sync and backup | Compatibility rejection, unpair during I/O, changed copy source, concurrent publications, failed reads | `test/sync/`, `test/backup/` |
| Platform integration | Permissions, shutdown, background execution, update/install flow | Target-platform checks; [Linux packaging](../tool/linux/README.md) |

Automated tests, native loopback checks, live-provider checks and physical-device
checks establish different things. Record the revision, platform, workload,
failures and skips when reporting results. A controlled seed does not establish
public-swarm availability; HTTP adapters do not establish live Drive behavior.
