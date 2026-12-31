#!/usr/bin/env bash
# Runs all app and engine tests, or with arguments just those app tests:
# tool/run_tests.sh test/player. App files share processes, see
# bundle_tests.dart. --app leaves the engine out.
set -euo pipefail
cd "$(dirname "$0")/.."

if [ "$#" -gt 0 ] && [ "$1" != --app ]; then
  exec flutter test --no-pub "$@"
fi
bundles=$(dart tool/bundle_tests.dart)
if [ "${1:-}" = --app ]; then
  # shellcheck disable=SC2086
  exec flutter test --no-pub $bundles
fi

# shellcheck disable=SC2086
flutter test --no-pub $bundles &
app_pid=$!
# The engine's native registries are process-wide: one file at a time.
(cd packages/torrent_stream && dart test --concurrency=1) &
engine_pid=$!
trap 'kill "$app_pid" "$engine_pid" 2>/dev/null || true' INT TERM
status=0
wait "$app_pid" || status=1
wait "$engine_pid" || status=1
exit "$status"
