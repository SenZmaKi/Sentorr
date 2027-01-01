# Moving playback on one Mac

Two real Sentorr processes, Lab Phone and Lab TV, each with its own data,
identity, server and native player. The phone plays a film; the lab taps the TV
in its picker, then the phone, and so on, and times each move.

```sh
python3 tool/move_lab/run.py
```

Windows stay hidden and silent. It needs `ffmpeg` for the default film, or
`--media /path/to/video.mp4`. For each move it prints, in milliseconds:

- **tap to picture**: from the choice to the first new frame where it went
- **gap**: from the last frame where it was to that one
- **position**: how far apart those two frames are in the film

It fails when a move does, when both play at once, or when more than 1.5 s of the
film is lost. A frame counts when mpv gives it to its output. Whether it reached a
screen, how it sounds, Wi-Fi and Android are not covered.

| Option | |
| --- | --- |
| `--rounds 5` | Moves to the TV; it comes back between them |
| `--cold` | Choose at once, with nothing prepared |
| `--partial` | The phone plays an unfinished torrent, from a local seed |
| `--partial --late` | It comes back after the phone let go of its torrent |
| `--sidecar` | A chosen subtitle file goes along; one move, checked on the TV |
| `--partial --outage brief` | The phone hangs for 3 s after the move |
| `--partial --outage permanent` | The phone is gone; the TV goes on by torrent |
| `--show` | Both windows, to try by hand |
| `--no-build` | Reuse the last build |

The build replaces this checkout's macOS debug build. Each run's data and logs
stay in the printed folder under the app's container; delete it when done. The
two are introduced through that folder, which only this entry point does, and
are not announced to the network.
