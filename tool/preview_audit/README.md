# Seek preview audit

The production extractor is `lib/player/preview/extractor.dart`. It uses a
second paused mpv player, keyframe seeks, two software decoder threads and
240×136 bounded raw BGRA frames. `PreviewImage` displays them without a JPEG
encode/decode round trip. The unused per-frame FFmpeg engine experiment was
removed; the shared FFmpeg bindings remain in use for intro audio detection.

Requests debounce for 180 ms into five-second buckets. The controller keeps
48 frames / 8 MiB at most and releases an idle decoder after five minutes.
Hover movement retains the last frame until a replacement is ready; known
missing coverage hides it. Leaving the track or changing source clears it.
Until the first thumbnail is ready, the bubble shows only the pointer time.

Preview reads use the verified-pieces-only `/preview` route, never playback's
piece scheduler. Completed local files work too; paired-device streams are
excluded. Main playback seeking still uses the exact requested time.

## Native audit

Run on macOS with the supplied codec fixtures and Homebrew mpv:

```sh
SENTORR_PREVIEW_AUDIT=1 SENTORR_PREVIEW_MODE=keyframe flutter test tool/preview_audit/preview_benchmark_test.dart --reporter expanded
```

Use `SENTORR_AUDIT_LIBMPV` to select a library and
`SENTORR_AUDIT_OUTPUT_PREFIX` to keep output separate from earlier evidence.
`SENTORR_PREVIEW_MODE=exact` compares exact seeking. The normal suite skips this
native audit. Fixture generation is documented in `tool/codec_lab/README.md`.

The test measures extraction and Flutter raw-frame decoding, checks dimensions
and frame content, and compares CPU during headless playback with/without
uncached extraction. It writes `<prefix>_native_results.json` and
`<prefix>_playback_results.json` here.

[COMPARISON.md](COMPARISON.md) records the exact/keyframe and JPEG/raw comparisons.
Existing JSON and dated reports retain the original measurements; older reports
may describe superseded capture formats or instrumentation. They do not establish
current packaged performance, visible smoothness or incomplete-torrent behavior.

## Live diagnostics

Stats for Nerds exposes request-driven counters, extraction/request latency and
cache usage, included in copied stats and recordings. For an independent CPU/RSS
trace, the bounded process sampler is still available:

```sh
python3 tool/preview_audit/sample_process.py PID /tmp/sentorr-preview-cpu.jsonl 900
python3 tool/preview_audit/sample_process.py --wait-for-sentorr /tmp/sentorr-preview-cpu.jsonl 900
```

Compare a hover-free playback baseline with uncached and cached hovers. Native
polling adds unmeasured instrumentation cost; process RSS includes allocator
retention and is not isolated decoder memory. No browser inspection is required.
