# Sentorr ecosystem

Status: agreed design, partly built. [ARCHITECTURE.md](ARCHITECTURE.md) and
[PEER_PLAYBACK.md](PEER_PLAYBACK.md) describe what ships today. Each slice below
replaces part of them and updates those documents as it lands.

**You own one Sentorr that happens to have several screens and disks.** The
app never asks what another device has. It asks what you have, and where it
should happen.

## The moments

These are the product. A technical choice that breaks one is the wrong choice.

1. **Walk up.** A film plays on the phone. Open Sentorr on the TV and it is
   the first thing focused, on the current frame. One press moves it.
2. **Throw.** Pick the TV in the player. The picture lands there and the phone
   becomes the remote.
3. **The phone knows.** Its volume buttons and lock screen control what is
   playing, wherever that is.
4. **No TV typing.** Focus a text field on the TV and the phone offers its
   keyboard.
5. **One library, one queue.** An episode added on the laptop is in the TV's
   queue at once.
6. **Nothing dies.** When the device supplying the video leaves, playback goes
   on from another copy at the same position.

## Rules

- **Pairing is the permission.** Paired devices control each other fully,
  including deleting. A remote action confirms only if the same local one does.
- **Never move or start playback without a press.** Preparing is silent.
  Convenience that surprises someone in another room is not convenience.
- **External means an icon and a name**, on the same row, card or control used
  for local things. No separate sections.
- **Act first, reconcile after.** A control responds on the press, then
  corrects if the device disagrees.
- **Asleep is not an error.** What a sleeping device holds stays visible and
  dimmed. Requests it can carry out later wait for it.
- **Ask only when the choice costs something:** mobile data, a large drop in
  quality, or lost files.
- **Not allowed:** "Connecting…" screens, refresh buttons, countdowns before
  using your own copy, polling.

Scope: the home network, one person. Drive keeps syncing history elsewhere.
Sessions and state records carry a `profileId`, always `default` for now, so
profiles do not need another format.

## Targets

Measured between two physical devices on home Wi-Fi, 95th percentile.

| What | Target |
| --- | --- |
| Press on one device to reaction on another | 100 ms |
| Throw to a prepared device, picture and sound | 500 ms |
| Throw to an unprepared device; the source plays until it lands | 3 s |
| App opened to other devices showing | 1 s |
| Messages while nothing changes | Keepalives only |

## Layers

| Layer | Owns |
| --- | --- |
| Household | Who is trusted |
| Link | One live connection per pair of devices |
| State, live, commands, bytes | What travels, each with its own rules |
| Library and session | Copies of titles; playback that can move |
| UI | One app, with devices as places |

### Household

Pair a device with any member and all members trust it. Each device shares its
roster, additions and removals with when each happened, as the live topic
`household`; the latest wins, and a removal wins a tie. It is not signed: any
member may add or remove any other, so the link's certificate is proof enough.
A removal applies at once on devices in reach. One that is away trusts the
removed device until it next hears from a member; this cannot be avoided
without a server. A removed device that is told drops everyone.

**Built** ahead of slice 3 in `lib/sync/household.dart` and
`household_sync.dart`. Pairs made before merge into one household when they
next connect, with no need to pair again.

A new device on the network is offered where there is a keyboard or touch
("Living room TV is nearby · Add"), and asks the other to show its code without
opening Settings there. It asks only while Sentorr is in sight with no full
player, and after three turned down in a row only once pairing is opened by
hand. Both viewers still confirm the code.

### Link

A WebSocket at `/v2/link` on the existing HTTPS server, with the same pinned
certificates on both sides. Compression off; JSON messages.

- Both devices may dial. When two connections exist, the one dialled by the
  smaller device ID stays. That device decides alone: it sends its `hello`
  only on the connection it wants, and the other takes that as the answer. It
  first pings its own link when the other dials again, since a dead one must
  not win.
- `hello` carries the protocol, capabilities and state digests once per
  connection. A missing capability turns off one feature, not the device.
- Redial on an mDNS sighting, network change or app resume, otherwise with
  backoff. The last known address is tried while mDNS is still looking.
- A ping every 15 s, and at once when a command goes unanswered for 1 s. Pings
  also measure the clock offset between the devices.
- Unpairing closes it. Certificates are checked on connect and again before
  each command runs.

Video, copies, subtitles and large catch-ups use separate HTTPS requests, so
bulk data never holds up a pause. The compatibility probe before each of those
requests goes; the declaration on the response is still checked before use.

`Link` is an interface. A transport that works away from home, such as iroh,
can be a second implementation later.

**Checked:** Dart 3.13.1 accepts a WebSocket with pinned certificates on both
sides, and refuses an unpaired client and a wrong server certificate. On
loopback on one Mac the round trip was 0.24 ms (median) idle, and 0.6 ms with
1.2 ms at the 99th percentile while a 113 MB/s transfer ran beside it.

A separate connection is not enough on Wi-Fi. An Android 17 phone sending video
at 2.4 GHz held everything else it sent for 1 to 2 s, which closed the link. The
link is therefore marked DSCP CS5: pings marked so took about 50 ms beside the
same transfer, against 158 ms unmarked, and none took over 500 ms. A held film
buffers 16 MiB at most, as the device that sends it is still playing.

### What travels

| Kind | Examples | Rules |
| --- | --- | --- |
| State | History, lists, follows, roster | Existing merges and revisions. Changes only; digests on connect find drift |
| Live | Session, transfers, free space, focused text field | One owner. Snapshot, then numbered changes. Gone with the link |
| Commands | Play, seek, move, queue, download, delete | An ID, so a retry runs once. Playback expires; downloads and deletes wait |
| Bytes | Streams, copies, subtitles | Pulled, versioned, resumable |

| Message | Fields |
| --- | --- |
| `hello` | protocol, device, capabilities, run, turn; digests in slice 3 |
| `live` | topic, sequence, snapshot or change |
| `command` | id, name, arguments, session epoch, expiry |
| `result` | command id, outcome, reason |
| `state` | domain, records |
| `ping`, `pong` | sender's monotonic time; the answer adds its own |

A gap in a topic's sequence asks for a new snapshot. Unsent changes to one
topic are merged, so a slow device gets the latest rather than a backlog. A
drag on a scrubber sends at most ten seeks a second and always the last.

Capabilities are `play`, `control`, `store` and `type`. A Chromecast could
later be a device with only `play`.

## The session

```text
Session
  id, profileId
  epoch       one higher after every move; lower ones are ignored
  renderer    the device showing the picture
  item, queue
  anchor      position, rate, renderer's time
  tracks, captions, delays, speed
  volume      the renderer's own
  status      preparing | playing | paused | buffering | ended
  source      where its bytes come from
```

- Only the renderer changes the session, and only it records watch progress.
  Others send commands; the last to arrive wins.
- Viewers calculate the position from the anchor and clock offset. A new
  anchor is sent on play, pause, seek, stall or speed change, not on a timer.
- Volume does not move between devices: 30% on a phone means nothing to a TV.
- If the renderer vanishes, other devices keep the session as something to
  continue from its last position.

### Moving it

"Play on TV", "Continue here" and moving between two other devices are one
operation, started from anywhere.

1. **Warm.** Opening the device picker, or opening Sentorr on a TV or desktop
   while something plays, makes the target open the item paused at the live
   position. Nothing shows and no sound plays. It is dropped after 60 s unused.
2. **Commit.** Once the target holds a frame a little ahead, the source plays on
   until it is there, pauses and answers with its exact position and the next
   epoch.
3. **Land.** The target plays from the held frame, or seeks if it was missed,
   and publishes the session. The source shows the remote.
4. **Detach.** The target looks for its own source: a file it has, another
   device's finished copy, then the torrent. It switches without a visible
   break or stays where it is.

Failure rules:

- Warming fails: the source never stops, and the picker says why.
- The answer to commit is lost: the target repeats the same command ID.
- The target may start only within 3 s of the commit. If it reports a failure,
  or 5 s pass with the link up and no session from it, the source resumes and
  takes the session back with an epoch above the one it gave.
- The link drops after commit: the source stays paused and offers Play. A
  pause is better than sound from two rooms. Linked again within 30 s, it
  follows the target if that plays, and otherwise resumes by the rule above.
- Two devices claim one session: the higher epoch wins and the other pauses.
- The device that sends the video goes: after 5 s out of touch the target starts
  its torrent beside the buffer that still plays, and goes on from it when that
  runs out. Another device's copy is tried only while the torrent is not ready.

A target already playing is not warmed, since that needs a second decoder.
Throwing there replaces what it plays, after the new item is ready to open.

## The library

An item has copies. A copy has a device, release, quality, size, how complete
it is and whether it can be reached. `infoHash` and file index identify the
same file across devices.

`MediaFinder`'s fixed order becomes one ranking: a finished file here, a
finished file on a device in reach, a partial stream, then a torrent. Playing
from another device does not ask. `Elsewhere` and its sections go; every row
gets its devices from the copies.

Partial copies may go through libtorrent, by giving it household devices as
peers (`TorrentHandle.connectPeer`). That would verify pieces and draw from
several devices. It must be tested with VPN binding, which may block the local
network.

## Limits we cannot design away

- Android restricts apps from opening themselves from the background, so a
  closed TV app may be unable to answer a throw. Until a prototype shows a
  reliable way, the TV appears only when it can answer.
- Android suspends background apps. A phone supplying video or acting as a
  remote needs a foreground service. The `dataSync` type is limited to
  [six hours a day](https://developer.android.com/develop/background-work/services/fgs/timeout)
  for apps targeting Android 15; the remote should use a media type.
- A phone that is only idle in a pocket is asleep.

## Slices

Protocol v1 is removed as it is replaced, with no compatibility layer. All
devices update together, and pair again once in slice 3.

1. **Phone and TV, perfect.** Link, sessions, moving, remote control, lock
   screen, walk up and keyboard. Moments 1 to 4 and 6.
2. **One library, one queue.** Copies, a single Downloads page, downloading to
   another device, requests that wait. Moment 5.
3. **Household and efficiency.** Roster, state changes instead of full state,
   copies from several devices.

### Slice 1 tasks

Tasks 1 and 3 can run side by side. Nothing after 7 starts until a throw
between two real devices feels right.

**1. Link.** New `lib/sync/link/`; a `/v2/link` route in `lib/sync/server.dart`;
dialling from `lib/sync/service.dart`.
Done when paired devices connect within 1 s, reconnect after a drop, settle on
one connection when both dial, refuse a stranger and close on unpairing.

**2. Live topics.** New `lib/sync/live/`: publish, snapshot, changes, gaps,
clock offset. Move peer transfer progress onto it.
Done when the 5 s library poll in `lib/sync/peers.dart` is gone and progress
still moves.

**3. Split the controls from the engine.** A `PlaybackControls` interface over
what `PlaybackEngine` and `PlayerSessionNotifier` do for the viewer: play,
pause, seek, speed, volume, tracks, captions, queue, and their current values.
The local version wraps the engine. Thirteen files in `lib/ui/pages/player/`
take `PlaybackEngine` now, and eight of them reach into `engine.player`. The
picture, screenshots, frame stepping and nerd stats stay local.
Done when local playback behaves as before with no protocol work involved.

**4. Session and commands.** Publish the session from
the player's controls; commands with IDs, epochs and
expiry.
Done when a test device can fully drive another and a repeated command runs once.

**5. The remote.** A linked version of `PlaybackControls`; the player page with
artwork in place of the picture; the mini player for a session elsewhere. Name
it apart from `player_remote.dart`, which is the TV's D-pad.
Done when every control on the phone works on the TV, and reacts on the press.

**6. Warm playback.** *Prototype first.* The engine lives only while
`PlayerPage` is mounted, and `playbackEngineProvider` attaches history, Discord
and presence. Warming needs an engine from `createPlaybackEngine` with none of
those, adopted by the page on landing. Check that Android decodes a first frame
before a view is mounted, including with direct surface output.
Done when a warmed item starts within target and an unused one leaves no trace.

**Checked:** On macOS, mpv and MediaKit's texture hold the first frame with no
widget, and play on from it in 50 to 90 ms with one test film and about 400 ms
with another. No real window has shown it yet. Moving that frame needs an exact
seek, which decodes everything since the last keyframe: 290 to 530 ms for 1 to
4 s on one Mac with 1080p H.264, once mpv drops the frames nobody sees. So the
source should keep playing until it reaches the held position, and only then
hand over. The code of Flutter and MediaKit says Android holds the frame too,
on every output; no device has shown it yet. See `lib/player/warm/`.

**7. Move.** The four steps and every failure rule, with the queue. A device
picker component, used by the player first. Replaces the earlier handoff and its card
on Home, and works over an open player.
Done when each failure rule has a test and `tool/move_lab` runs the move
between two processes.

**Built, except a detach without a break.** `lib/sync/move/`: whoever starts a
move only tells the target (`move.prepare`, `move.here`), and the target asks
the source for the rest (`move.offer`, `move.commit`, `move.failed`). Changing
where a playing video comes from stops the player for a moment, so the target
stays on the source and looks elsewhere only once that is gone. Opening Sentorr
does not warm anything yet; the picker does. Play on another device
(`move.play`) starts a title there as Play would. Between two debug builds on one
Mac, a prepared move shows its first new frame about 450 ms after the choice and
30 to 50 ms after the other device's last; the first move after launch takes
about 1 s. Not yet run on a phone or TV.

**8. Lock screen and volume.** *Prototype first.* The app has no media session.
Add one in Kotlin for local playback and for remote playback with its own
volume handling, held by a foreground service while a session is active.
Done when a locked phone pauses the TV and its volume buttons change the TV's.

**Built.** `lib/player/media_session/media_controls.dart`
puts what plays here, or else what this phone controls elsewhere, in Android's
controls. It never opens a player, first shows while the app is in sight, and
waits 1 s before going so that a move does not flicker. A pause of 30 minutes
out of sight ends it until the app is back. Volume buttons go up to the TV's
normal level, 100 of 200, or back to a louder one chosen in the app.

**Checked on a OnePlus 13R:** its battery manager froze the app within minutes
of locking, whatever Android's own battery exemption said, and its links died.
It leaves the app alone while it sends a video. So nothing tries to stay awake:
the link is checked when the screen lights up, a press waits up to 8 s for it,
and the controls stay for 2 minutes of running time without one. A pause from
the lock screen landed about 0.4 s after the tap. With the screen off, the
volume buttons stop working once the phone freezes the app.

**9. Walk up and keyboard.** The TV's Home starts on the live session. A
focused TV text field is a live topic, and the phone in use offers to type.
Done when both work from a cold app start.

**Keyboard built, not yet run between two real devices.** `lib/sync/typing/`:
on a TV the field with focus is the live topic `field`. Another device with
Sentorr on screen offers to type into it, and only a press opens its keyboard.
`field.type` and `field.submit` carry the whole text, so a repeat is harmless,
and wait for a link that dropped. The TV takes it as from its own keyboard. A
password field says only that it is one.

### Before slice 2

Use it for a week on a real phone and TV. Run each moment and record times
against the targets. Then pull the plug on each device in the middle of each
moment. If it does not make us grin, fix it before going wider.
