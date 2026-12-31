# Verification

- Fixture generation: 13 files, approximately 100 MB; ffprobe stream metadata
  captured for every clip in `assets/samples.json`.
- Static analysis: final source passed with no issues.
- Windows release build: successful on this Windows 11 x64 host.
- Windows native smoke check: 12/13 passed playback progression, video decoder
  output dimensions, expected audio decoder presence and seeking.
- Track-switching fixture: two audio and two subtitle tracks discovered;
  audio and subtitle selection commands accepted. Visual subtitle styling and
  audible switching still require human inspection.
- **TrueHD failed:** bundled runtime reported `Failed to initialize a decoder
  for codec 'truehd'.` Video continued; this is retained as a compatibility finding.
- H.264, HEVC, HEVC Main10, AV1, VP9 and the synthetic 4K60 fixture reported
  `d3d11va-copy` hardware decoding on this host. H.264 Hi10P reported software
  decoding (`hwdec-current=no`). This is hardware-specific, not a platform guarantee.
- Startup output-drop counts of 0–2 were observed in the brief smoke check.
  These samples are too short to establish sustained playback performance.
- The smoke report is saved in `validation/windows-smoke.json`.
- Android release APK: built successfully on this host; no Android runtime test
  was possible because no device/emulator was connected. Build emitted obsolete
  Java 8 source/target warnings from third-party plugin compilation.
- macOS/Linux: platform source and build workflow provided; not built or run on
  this Windows host. CI jobs have not been executed.
- No iOS target.

The included corpus does not cover every codec/profile combination. In particular,
HDR/Dolby Vision, Atmos, DTS-HD MA and embedded PGS require additional fixtures.
No visual verification, battery test, torrent delivery test or browser inspection
was performed.

## Windows follow-up

The user confirmed all video fixtures play and clip 12 displays subtitles.
Silent clips 1–4 and the steady tones in clips 5–12 match the fixture contents.
The user's report for the 4K60 fixture shows d3d11va-copy, approximately 60 FPS
and zero decoder/output drops in that snapshot.

After adding explicit fixture expectations, default subtitle selection and native
libass rendering, analysis and the Windows release build passed. The repeated
native smoke check decoded non-empty text from both SRT and ASS tracks in clip
12. Overall result remains 12/13 because the bundled Windows decoder cannot
initialize TrueHD audio. Native text decoding is not visual verification of ASS
styling. The original user report is preserved as sentorr-codec-report.json.

## Current libmpv comparison (2026-10-01)

The previously noted TrueHD gap is specific to the original bundled binary.
Its decoder list (mpv 0.36 git / FFmpeg n6.0) contains 135 entries and omits
TrueHD and MLP. The shinchiro 20261001 x86_64 build (mpv 0.41 git / FFmpeg
N-127043) contains 521 entries, including TrueHD and MLP.

The same fixture decodes without errors in the installed FFmpeg and current
standalone mpv. mpv writes 10 seconds of non-silent, 48 kHz six-channel PCM.
Replacing only libmpv-2.dll in an isolated copy of the Flutter release yields
13/13 successful native smoke checks, including TrueHD, SRT and ASS. This checks
media_kit integration; it does not certify audible quality or visual styling.

The isolated executable is build/windows-current-mpv/codec_lab.exe; select
clip 10 for TrueHD. Original build output retains the original bundled library.
A normal Flutter build still uses media_kit's original dependency until we pin
an updated native library in the build configuration.

Evidence: validation/windows-mpv-comparison.json (versions, hashes and summary),
validation/windows-current-mpv-smoke.json, decoder-list JSON files and
validation/windows-current-mpv-playback.txt. Downloaded binaries and PCM output
are ignored under validation/mpv-current/. The portable build came from the
Windows builds linked by https://mpv.io/installation/.

## Cropped video fixtures (2026-12-30)

- FFprobe verified all three synthetic files are 1920×804, 30 fps, four
  seconds, using H.264 8-bit, HEVC 8-bit and HEVC Main10 as specified.
- FFmpeg decoded a frame from each fixture. All six sampled color bars met
  the same RGB tolerance used by the app's readback check (maximum
  observed channel error was 3 out of 255).
- The app and Codec Lab copies were verified byte-for-byte. The three app
  assets total 1,809,486 bytes.
- Twelve focused Flutter tests passed for ranking, known color matching,
  visual confirmation, cancellation, active playback exclusion, settings
  search, TV remote traversal at 962×541, initialization timeout handling
  and deferred cleanup. These use a simulated probe at the widget boundary.
- Hidden macOS release probe completed successfully using the app's native
  player and all four platform candidates. Hardware decoder activation
  and measured drops across the three clips were Auto (3/3, 0), Hardware
  (3/3, 0), Hardware copy (3/3, 3) and Software (0/3, 19). Auto ranked first.
  No color readback mismatches were reported. Unavailable readback is
  permitted by design, and the hidden smoke does not verify final display
  composition or replace visual confirmation.
- Hidden macOS release smoke (`SMOKE_VIDEO_COMPATIBILITY=true` with
  `SENTORR_SMOKE_REJECT_MEDIA` set to a VP8 clip, Apple M1) switched between
  Software, Hardware, Hardware copy and Auto on a running video. Requesting
  Hardware for VP8 was refused and Auto restored without stopping playback; a
  pause made during the refused switch was kept.
- Per-format configurations (2026-12-31, hidden macOS release smoke with
  `SENTORR_FORMAT_SMOKE=1`, Apple M1): 18 of 18 opens across H.264, HEVC,
  HEVC 10-bit, AV1 and VP9 in one player got their own configuration at the
  requested start position. The format is read in mpv's `on_preloaded` hook, so
  no other decoder ran first. mpv reports HEVC's bit depth only after a decoder
  opens: without a hint in the release name, 10-bit starts as HEVC and moves
  over within the first second or so when the two are configured differently.
- Android release smoke (2026-12-31, OnePlus CPH2691, Snapdragon 8 Gen 3,
  Android 17): the same 18 opens passed. Direct surface played all five
  formats, and switching GPU to Direct surface and back on a running video
  worked, keeping a pause made during the switch. An MJPEG video with audio,
  which MediaCodec cannot play, fell back to GPU on its own twice, and the next
  video returned to Direct surface. Detection chose Auto for every format, with
  no drops or color mismatches.
- These runs read mpv's state and frames, not the final picture on the panel.
  Android TV chipsets, including the MediaTek devices with corrupted video,
  remain untested.
