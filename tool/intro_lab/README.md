# Skip detection native smoke check

The app implementation lives in `lib/skip/`. See
[the feature guide](../../docs/playback/SKIP_INTRO_CREDITS.md) for its sources,
settings, cache and limitations.

`skip_smoke.dart` runs the production FFmpeg audio decoder and season matcher
inside a real app bundle. It uses a hidden window and temporary app storage.

```sh
flutter build macos --profile -t tool/intro_lab/skip_smoke.dart
SKIP_SMOKE_A=/path/S01E02.mkv SKIP_SMOKE_B=/path/S01E03.mkv \
  build/macos/Build/Products/Profile/Sentorr.app/Contents/MacOS/Sentorr
```

On sandboxed macOS builds, fixtures must be readable by the app: copy them
under `$HOME/Library/Containers/com.sentorr.sentorr/Data/tmp/` and pass those
paths. An arbitrary shell-readable path does not grant the app sandbox access.

The output reports decoded audio lengths, decode time and the intro match in
the second episode. Use two episodes with a shared opening; a null match can
be correct when a theme is absent or outside the ten-minute sample.

## Recorded experiments (Apple Silicon, December 2026)

The standalone CLI prototypes and duplicate detector implementations were
removed after integration. These observations explain the adopted approach;
they are historical measurements, not checks of every release or platform.

| Sample | Audio result | Frame result |
| --- | --- | --- |
| Devil May Cry (2025), E01–E04 | Shared intros 74–78 s; credits 179–186 s | Animated ending found 65–70 s late |
| Attack on Titan, E01–E02 | Shared intro 96 s; credits 94 s | Black-and-white ending found |
| Midnight Mass, E01–E04 | No long shared intro; credits music starts about 2 min late | Credits start found correctly |

Audio covers colourful endings; video can extend a late audio result backwards.
The first episode played has no season fingerprint to compare against.
IntroDB's Attack on Titan E01 timing was about 33 s early for the tested release,
which is why release chapters and local measurements have higher default priority.

Decoding an entire eight-minute video tail cost 44–270 s of CPU per episode.
Sampling the already-playing video avoided that second decode. Blocking
`screenshot-raw` every second caused 46 displayed-frame drops over four minutes;
async sampling every three seconds caused 0–2 across three runs. The app uses
async sampling every five seconds and stops once a credits run is confirmed.
These measurements do not establish performance on Android, Windows or Linux.

OCR was rejected: it required platform-specific libraries and language support,
and macOS Vision model compilation stalled during one experiment. No OCR code
is shipped. Fingerprinting and matching run off the UI isolate; audio reads only
already-downloaded windows through the app's bundled FFmpeg.
