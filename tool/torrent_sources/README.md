# Torrent source probes

Run from the repository root after `flutter pub get`. These commands contact
public providers; deterministic coverage lives in `test/torrents/`. The scheduled and manually
triggered **Torrent provider health** workflow reports live provider failures
independently of CI and release builds.

```sh
dart run tool/torrent_sources/probe.dart
dart run tool/torrent_sources/resolve.dart 'Example Show' - 2 3 2020
dart run tool/torrent_sources/show_probe.dart
dart run tool/torrent_sources/batch_probe.dart
```

`probe.dart` checks individual adapters and prints JSON. Arguments are title,
IMDb ID (`-` for absent), season, episode (`-` for a pack), optional year. With
no arguments it uses Big Buck Bunny. Provider failures set a nonzero exit status;
a successful zero-match search does not.

`resolve.dart` prints ranked candidates and failures. `show_probe.dart` runs a
fixed set of show queries; `batch_probe.dart` compares episodes, season packs
and series batches. Their JSON reports go to the ignored
`.performance-profiles/torrent-sources/` directory. `show_probe.dart` accepts an
optional output path as its first argument.

Record the revision and run time with shared results. Match counts and seeders
are transient provider reports. These probes do not verify swarm connectivity,
media bytes, codec support or playback.
