# Running and maintaining tests

From the repository root, after resolving app and package dependencies:

```sh
./tool/test.sh
```

This runs the complete app suite with four workers and the complete torrent
package in two independent Dart processes. Each package process runs one test
file at a time. The script waits for all three commands and returns failure if
any command fails. Additional arguments go to `flutter test`.

For a focused app change:

```sh
flutter test --no-pub test/ui/page_stack_test.dart
```

For serial diagnostics or measurement:

```sh
flutter test --no-pub --concurrency=1
cd packages/torrent_stream
dart test --concurrency=1
```

The app's [configuration](../../dart_test.yaml) sets four workers. Flutter gives
each test file its own `flutter_tester` process, isolating native registries and
plugin state. The plain Dart package's [configuration](../../packages/torrent_stream/dart_test.yaml)
keeps concurrency at one because separate test isolates can share process-wide
native registries. Its two shards use separate OS processes instead:

```sh
# Run these in separate terminals, from packages/torrent_stream:
dart test --concurrency=1 --total-shards=2 --shard-index=0
dart test --concurrency=1 --total-shards=2 --shard-index=1
```

CI runs the app quality job and both package shards as parallel jobs. Neither
sharding nor trimming omits the native engine checks. The original
“Format, analyze, and test” check aggregates app quality and both native shards,
so it cannot succeed if a shard fails. Release builds still wait for the
entire reusable CI workflow. Local timings are not predictions of CI VM
performance; increase worker counts only after checking runtime and reliability.

## Coverage retained by the cleanup

The [audit](test-suite-audit.md) records the exact consolidation decisions and
surviving assertions. The implemented cleanup removes 79 repeated app case
executions and adds one layout-boundary case. Two opt-in benchmarks move outside
default discovery. Six unrelated skip-feature cases added since the original
audit were preserved, so the current default suite contains **1,428 cases**.

No independent race, security, persistence, native-byte or recovery scenario was
removed. All 115 torrent-package cases remain; measured shard sizes are 67 and
48, with no overlap. The shared nine-case page-layout matrix checks navigation
and actual pages; separate tests retain responsive input, size, text, theme,
reachability and content-specific contracts.

The followed-series backup fixture now contains real followed data. Page-stack
tests now exercise actual focus traversal and activation. Consolidated storage
failure coverage checks both no retry and engine release. Temporary mutations
in a disposable source copy confirmed that the surviving tests reject:

- A full-disk error incorrectly switching to another torrent.
- Migrating credentials without scrubbing the backup file.
- Shifting the medium-width breakpoint from 600 to 601.

## Local measurements (2026-12-13, macOS, eight logical cores)

| Run | Result | Runner elapsed |
| --- | --- | ---: |
| Original app baseline, serial | 1,500 passed, two opt-in skips | 402.0 s |
| Trimmed app, four workers | 1,428 passed, no skips | 178.4 s |
| Trimmed app, serial diagnostic | 1,427 passed; one teardown error (subsequently fixed) | 415.2 s |
| Native shard 0, serial within process | 67 passed | 39.1 s |
| Native shard 1, serial within process | 48 passed | 27.4 s |
| Final `./tool/test.sh`, after the teardown fix | 1,428 app, 67 + 48 native passed | exit 0 |

The four-worker app and both native shards were started together, matching the
local runner's process arrangement. The native shards finished before the app.
The original baseline predates the six additional skip cases. The trimmed serial
comparison used the same case content and exposed a pre-existing skip-store
teardown race: asynchronous persistence could recreate the temporary directory
during deletion. The test fixture now awaits its real `JsonFileStore.flushed`
before cleanup. No delay, retry or exception suppression was added. The final
`./tool/test.sh` row includes this correction.

## Explicit tools and platform limits

Preview benchmarks retain their flags, media inputs and output artifacts:

```sh
SENTORR_PREVIEW_AUDIT=1 flutter test --no-pub tool/preview_audit/preview_benchmark_test.dart --reporter expanded
```

See the [preview tool](../../tool/preview_audit/README.md) for mode/input details.
Without the flag, both benchmarks intentionally skip. Real-mpv tests retain their
existing platform/build prerequisites; inspect skip output on other hosts.

The streaming lab retains its separate HTTP tests because it still owns its own
server implementation. Its local dependency setup was unresolved during the
audit; this is separate from the passing production package. Release-script tests
also remain separate from the app runner:

```sh
uv run --no-project --with pillow python -m unittest discover -s tool/release/tests -v
```
