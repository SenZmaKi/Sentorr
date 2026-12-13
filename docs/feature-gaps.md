# Feature gaps

Features common in streaming apps that Sentorr lacks, found by searching `lib/`
on 4 December 2026. Items 1–2 are the gaps users hit first. Discord status
shipped on 5 December 2026. Skipping intros and credits is implemented locally
as of 13 December 2026 and pending release.

## Already covered

- **Playback:** continue watching, up next with an end screen, skipping
  intros and starting the next episode at the credits
  ([how](playback/SKIP_INTRO_CREDITS.md)), speed control, sleep timer, frame
  stepping, screenshots, YouTube-style shortcuts, stats for nerds.
- **Windows:** picture-in-picture, pop-out and mini player.
- **Tracks:** audio and subtitle choice from inside the torrent.
- **Library:** lists, following series with release alerts, auto and smart
  downloads, search filters.
- **Devices and network:** device sync and handoff, VPN interface binding with
  a proxy, Google Drive backup.
- **Desktop:** Discord status showing what is playing.

## High value

1. **Online subtitle search** (OpenSubtitles, Subdl, Wyzie). Subtitles only
   come from inside the torrent, so most YTS and scene releases have none or
   English only.
2. **Subtitle timing and look.** No control shifts subtitle timing; the delay
   only shows in nerd stats. No size, font, colour, background or position
   settings either.
3. **Casting** to Chromecast, DLNA or AirPlay. The local media server in
   `lib/sync/media_proxy.dart` could back a DLNA renderer or a Chromecast
   default receiver.
4. **Trailers.** The IMDb model has the title's main video
   (`lib/imdb/models/details.dart`), but no screen shows it.

## Medium

5. **Trakt, Simkl and Letterboxd:** import watch history and watchlists, and
   scrobble what you watch.
6. **Person pages:** cast cards can't be tapped, so there's no filmography.
7. **Upcoming episodes calendar** from the data in `lib/following/`.
8. **Watch history page** with entries you can remove.
9. **Audio controls:** audio delay, loudness normalisation or night mode, and
    stereo downmix.
10. **Open in external player** (mpv, VLC, IINA) as a playback fallback.

## Lower or situational

11. **Profiles:** separate watching state per person.
12. **Watch party:** synced playback with a friend, building on continuity.
13. **Torznab, Jackett and Prowlarr** for user-added indexers.
14. **Android TV:** D-pad-friendly layout and focus handling.
15. **Parental filter** using IMDb age ratings.
16. **Video enhancement:** HDR tone mapping, mpv shaders such as Anime4K or FSR.
17. **Bandwidth schedule:** alternate speed limits by time of day.
