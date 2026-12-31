# Native media libraries

Sentorr selects its own libmpv and FFmpeg builds through the five
`media_kit_libs_*` overrides in `pubspec.yaml`. The media_kit Dart packages (`media_kit`, `media_kit_video`)
stay upstream. The overrides pin `sentorr_media_libs` at `d420260`, whose
packages download release `v0.1.0-pre.3`. Audio detection uses the shared FFmpeg
bindings in `lib/shared/ffmpeg/`; seek previews still use mpv. The build and
validation design below records the native-library requirements; it does not
certify runtime testing on every platform.

## Why

media_kit's binaries (mpv 0.36, FFmpeg 6.0, 2023) are behind on every platform:

- No TrueHD/MLP or PGS decoders (132 decoders on macOS, about 135 on Windows,
  same whitelist on Android). Blu-ray remuxes lose their main audio track or
  their only subtitles.
- About 6 lavfi filters on macOS and Android, with no `scale`, `yadif`/`bwdif`,
  `loudnorm` or `blackdetect`.
- FFmpeg is linked statically into `libmpv-2.dll` with no exported `av*`
  symbols, so Dart cannot call FFmpeg directly on Windows.
- Linux uses the build host's libmpv, so the AppImage carries Ubuntu 22.04's
  FFmpeg 4.4, unlike the other platforms.
- The Windows build repo is archived; the Android and Apple ones see little
  maintenance.

Calling FFmpeg directly is what makes audio fingerprinting for intro detection,
audio decoding possible; credits frames are sampled from the playing mpv video
(`tool/intro_lab/README.md`).

## Decisions

- **License:** GPL builds (mpv `-Dgpl=true`, FFmpeg `--enable-gpl
  --enable-version3`, never nonfree); Sentorr is GPLv3. Publish each release's
  build scripts and pinned source revisions. Add GPL-only components only when a
  feature needs them.
- **Repo:** a sibling repository with its own CI that publishes versioned
  release archives, like `../libtorrent_dart`.
- **One version set everywhere:** mpv 0.42.x, FFmpeg n9.1, libplacebo 7.387,
  dav1d 1.5.x, libass 0.17.x, all pinned. One FFmpeg major version means one set
  of Dart FFI bindings.
- **Shared FFmpeg:** `libavcodec`, `libavformat`, `libavutil`, `libswresample`,
  `libswscale` and `libavfilter` ship as separate libraries, and libmpv links
  against those exact copies. Dart loads the same files.
- **Components:** every decoder, parser and demuxer; the lavfi filters; platform
  hardware decoding; libass and libplacebo. The `spdif` muxer, which surround
  passthrough needs, is the only muxer. No encoders, programs or avdevice.
- **Stalled decoders:** on Android, FFmpeg gives up on a MediaCodec decoder that
  makes no progress for 3 seconds and mpv continues in software. Direct surface
  cannot show software frames, so `VideoCompatibilityController` moves that video
  to GPU output.
- **Targets:** Windows x64 (arm64 best-effort), macOS universal (arm64 and
  x86_64), Android arm64-v8a, armeabi-v7a and x86_64 (no x86), Linux x64 and
  arm64. No iOS.

## Per-platform build

| Platform | Base | Notes | CI estimate |
| --- | --- | --- | --- |
| Windows | Fork [shinchiro/mpv-winbuild-cmake](https://github.com/shinchiro/mpv-winbuild-cmake) (active; media_kit's old build was a trimmed copy) and apply [zhongfly](https://github.com/zhongfly/mpv-winbuild)'s `build-shared-ffmpeg.patch` | llvm-mingw cross-build on Linux, UCRT. Pin every package's `GIT_TAG`, because upstream tracks HEAD. Only the C ABI crosses into the MSVC-built app; free FFmpeg/mpv memory with `av_free`/`mpv_free`, never the MSVC CRT. | Cold 3–4 h (toolchain), cached 40–60 min |
| Android | Fork [mpv-android buildscripts](https://github.com/mpv-android/mpv-android/tree/master/buildscripts) | Already GPL, shared FFmpeg, current versions, 16 KB pages. Add `--disable-avdevice`. Also build media_kit's MIT [`libmediakitandroidhelper.so`](https://github.com/media-kit/media-kit-android-helper) and package `lib/<abi>/*.so` jars as media_kit expects. Shared libavcodec lets media_kit fall back to `av_jni_set_java_vm`. | Cold 15–20 min per ABI, cached ~5 min |
| macOS | Own bash scripts modelled on [IINA's deps-buildscripts](https://github.com/iina/deps-buildscripts) (no licence; rewrite, don't copy) | Build arm64, cross-compile x86_64, `lipo`, `@rpath` install names, package as xcframeworks named as media_kit expects (`Mpv.framework/Mpv`, `Avcodec.framework`, …). Sign inner code first with the app's Developer ID during the app release, not in this repo. | 25–35 min |
| Linux | Own from-source script in the existing `ubuntu:22.04` release container | Meson ≥ 1.3 from pip; libplacebo with submodules and OpenGL only (`-Dvulkan=disabled`); FFmpeg with VAAPI, VDPAU and NVDEC; mpv `-Dlibmpv=true -Dcplayer=false`. Install to a prefix exposed through `PKG_CONFIG_PATH`, with a `$ORIGIN` rpath. Hardware driver libraries (libva, libdrm, GPU drivers) come from the host, never the AppImage. | 15–25 min per arch, native runners |

Size: roughly 22–30 MB of native libraries per Android ABI uncompressed (about
10–12 MB compressed in the APK), and about 25–35 MB compressed for the Windows
archive, versus about 12 MB and 30 MB today. These are estimates until the
first builds.

## Integration with Sentorr

`media_kit` loads libmpv by name, but `media_kit_video`'s native plugins link
against it when the app is compiled: through `pkg-config mpv` on Linux, and
through `${CMAKE_BINARY_DIR}/libmpv/{libmpv.dll.a,include}` on Windows, which
`media_kit_libs_windows_video` downloads into. So fork the five small
`media_kit_libs_*` packages into the build repo, point their downloads and
checksums at our releases, add the FFmpeg libraries to their bundled files, and
select them through `dependency_overrides`. The Linux package downloads its
prefix tarball during CMake configuration, sets `PKG_CONFIG_PATH` for
`media_kit_video`, and bundles the versioned shared libraries.

On macOS, Dart must load FFmpeg from the same bundled framework paths the
plugin links, or two copies get loaded at once (see
[macOS native playback](MACOS_NATIVE_PLAYBACK.md)).

## Verification gates

The build repo's CI fails a release when any of these fail:

- **Required decoders and filters:** `truehd`, `mlp`, `pgssub`, `dca`, `eac3`,
  `libdav1d`, `hevc`, plus `scale`, `yadif`, `bwdif`, `loudnorm`, `blackdetect`
  and `silencedetect`. List them through `av_codec_iterate`/`av_filter_iterate`.
- **Exports:** `avformat_open_input`, `avcodec_send_packet`, `swr_convert` and
  `sws_scale` are exported and match the pinned FFmpeg version.
- **Android:** every `.so` LOAD segment is aligned to 16 KB.
- **Windows:** no unexpected runtime DLL imports (`libc++`, `libwinpthread`,
  `libgcc_s`).

In Sentorr, run `tool/codec_lab`'s native smoke check (13 fixtures, including
TrueHD) and `tool/player_native_smoke.dart` on each platform. Newer mpv behind
media_kit 1.2.6 is the main compatibility risk. A Windows mpv 0.41 drop-in
already passed 13/13 (`tool/codec_lab/VALIDATION.md`); the Android
`mediacodec` and surface path still need checking.

## Rollout

1. Windows, the furthest behind, with the archive layout media_kit expects.
   Validate with codec_lab.
2. Android, then macOS, then Linux, each behind the same gates.
3. A shared Dart FFmpeg binding layer, then the intro-detection audio decoder.

## Risks

- **libc++ on Android:** libtorrent_dart links `c++_static` with hidden
  symbols. mpv's libplacebo would add `libc++_shared`. Prefer linking libplacebo
  statically with `--exclude-libs,ALL`.
- **Upkeep:** FFmpeg parses untrusted files, so rebuild on security releases.
  Pinned versions trade freshness for reproducibility.
- **Signing:** every nested macOS dylib and framework needs a hardened-runtime
  signature; FFmpeg libraries loaded by Dart must carry the app team's
  signature.
