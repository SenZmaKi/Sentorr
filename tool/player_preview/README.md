# Player preview

See the player as other devices show it, from a Mac.

## Run the app as another device

```sh
tool/run.sh --dart-define=PREVIEW=tv
```

`PREVIEW` is `phone`, `phoneUpright`, `tablet` or `tv` (`DevicePreview`). The
window takes that size and the app is laid out for touch or a remote: the mouse
is the finger; arrow keys, Enter and Escape are the remote. Debug builds only,
and the window's usual place is not overwritten.

It is still a Mac: there are no cut-outs, overscan is only what the layout adds,
and screen rotation, system bars and Android's picture-in-picture are missing.

## Draw it to files

```sh
PICTURES=/path/a.jpg:/path/b.jpg flutter test tool/player_preview/shots.dart
```

Writes PNGs of the player at each size, with panels open, to
`build/player_preview/` (or `OUT`). The first picture stands in for the video
and all of them for artwork. `LIGHT=1` draws the light theme, and
`--plain-name tv` only one device.
