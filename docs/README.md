# Developer documentation

Start with the root [README](../README.md#building-from-source) for builds,
[AGENTS.md](../AGENTS.md) for implementation conventions, and
[DESIGN.md](../DESIGN.md) for UI rules.

## Architecture

- [Application infrastructure](app-infrastructure.md): service ownership,
  persistence and lifecycle.
- [Networking](network-stack.md) and [IMDb backend](IMDB/README.md).
- [Torrent resolution](Torrent/TORRENT_RESOLUTION.md),
  [source adapters](Torrent/torrent-sources/README.md) and
  [filename parsing](Torrent/parser-evaluation.md).
- [Android TV](tv.md): focus, sizing and tests for pages used with a remote.
- [Playback integration](Torrent/torrent-playback-engine.md) and
  [downloaded timeline](downloaded-timeline.md).
- [Downloads](downloads/ARCHITECTURE.md), [queue API](downloads/README.md)
  and [integrity and recovery](downloads/integrity.md).
- [Device sync and backup](sync/ARCHITECTURE.md),
  [playing from another device](sync/PEER_PLAYBACK.md) and the
  [ecosystem design](sync/ECOSYSTEM.md) that will replace much of both.

## Development and operations

- [Verification checklist](sanity-checks.md) and
  [download integrity checks](testing/download-integrity.md).
- [Performance](performance/README.md).
- [Linux packaging](../tool/linux/README.md), [release signing](signing-keys.md),
  [nightly releases](nightly-releases.md) and [Android Drive OAuth](android-drive-oauth.md).
- [macOS native playback](playback/MACOS_NATIVE_PLAYBACK.md), the
  [native media libraries plan](playback/NATIVE_MEDIA_LIBS.md) and
  [skipping intros and credits](playback/SKIP_INTRO_CREDITS.md).
- [Feature gaps](feature-gaps.md) against common streaming apps.

Keep docs about current contracts, decisions and repeatable procedures. Tool
usage belongs beside the tool; generated reports stay outside maintained docs.
Completed audits and old benchmarks are available in Git history. Tests and
source own exact behavior and configuration defaults.
