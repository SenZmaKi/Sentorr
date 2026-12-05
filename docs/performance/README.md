# Performance

Use the [production harness](../../tool/performance/README.md) for measurements.
Record the revision, platform, viewport, workload and warm-up. Keep raw memory
maps, stack samples and captures outside the repository. Compare like-for-like
runs; Dart heap, decoded-image caches and native graphics allocations are
separate measurements and can overlap in process footprint.

## Retained decisions

- **macOS renderer:** `macos/Runner/Info.plist` disables Impeller in favor of
  Skia/Metal after controlled runs showed lower native rendering allocations.
  Recheck after Flutter engine updates. The measured engine used standard-color
  Skia surfaces; HDR/wide-gamut fidelity was not established. Changing this
  bundle setting requires a native restart.
- **Artwork:** `lib/ui/components/blurred_image.dart` bounds ambient blur
  rasterization. `AppImageCache` bounds decoded keep-alive images separately
  from its disk cache; `lib/shared/graphics_cache.dart` bounds reusable macOS
  Skia resources. Mounted images, live textures and player buffers remain
  additional allocations. Navigation mounts destinations lazily and retains
  visited state.
- **Playback:** the shared engine serves verified file-backed reads with
  bounded requests and backpressure. Player cache settings belong to
  `MediaKitTorrentAdapter` and `StreamingSettings`; transfer progress is not
  playable duration. See the [engine package](../../packages/torrent_stream/README.md)
  for byte-delivery details.
- **Session lifetime:** prepared and parked streams expire when unclaimed;
  taking a prepared session reuses discovery and verified pieces. See
  [playback integration](../Torrent/torrent-playback-engine.md).
- **Sync and persistence:** per-peer coordination serializes work and coalesces
  follow-ups. Conditional libraries and Drive checksum reuse avoid unchanged
  payloads; JSON writes coalesce pending replacements. See
  [sync architecture](../sync/ARCHITECTURE.md).

Old benchmark numbers and experiment logs are in Git history. They describe
specific revisions and do not establish current memory, startup time, frame rate
or public-swarm throughput. Codec and streaming lab results retain their own
scope and prerequisites beside the tools.
