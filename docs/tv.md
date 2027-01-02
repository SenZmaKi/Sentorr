# Android TV

A 1080p television lays out at about 960×540 and is driven by a D-pad. The app
runs there with `InputMode.remote`, known before the first frame. The shared
layer handles sizing, focus and Back; a page names its first focus, groups its
grids and is tested with the helper below. None of it affects touch or pointer.

The code is `lib/ui/components/remote/` (import `remote.dart`) and
`lib/ui/shared/layout/ten_foot.dart`.

## First focus

Wrap what the page should start on. It is focused as soon as it exists, however
late it loads, and never taken from something the viewer moved to.

```dart
InitialFocus(child: SButton.primary(label: 'Play', onPressed: play))
```

With several, the last built wins, so a loading state can name Back and the
content Play. Returning to a page goes to what it last had, then to whatever
took its place, then to its `InitialFocus`. `AppShell`, `showAdaptiveSheet`,
menus and previews supply the `PageFocus` this needs. A dialog opened any other
way wraps its content in `PageFocus(autofocus: true, child: ...)`.

A page with no `InitialFocus` leaves focus alone until a key is pressed.

## Focus groups

`Shelf` is already a row. Pass `itemId`, unique within the row, so focus stays
with a tile as others come and go. Its `action` and `subtitleLink` follow the
last tile instead of standing in the header, so Up and Down take one press a row.
Right reaches them once the tiles before have loaded, so nothing the viewer needs
early should be there in a row that keeps fetching more. A row showing a
`message` keeps them in its header.

A lazy grid needs its shape, and may be a sliver. `GridCascade.tile` marks the
items; without it, put a `FocusItem(index: i, id: id)` at the top of each.

```dart
FocusGroup.grid(
  itemCount: items.length, // Not counting placeholders.
  columns: columns,
  child: SliverGrid.builder(...),
)
```

`FocusGroup.row` and `.column` do the same for other lazy lists. A plain
`FocusGroup` keeps presses among a few controls while there is one that way,
e.g. one of two panes, and returns to the last used; `HeroActions` is one.

Elsewhere, Up and Down go to the next line of controls, and Left and Right to
what is level or in another pane. Left with nothing there goes to the rail.
A page that handles keys itself must let that press through.
`FocusNode.focusInDirection` follows the same rules.

## Controls on controls

A focusable control around others, such as a hero around Play or a card around
its links, is found first and leads to them:

- Down enters a tile of a shelf or grid, or anything 192 or taller, at the first
  control in its lower half. Up goes through any above, then back to it.
- Right enters anything but such a tile. In a short line of a list, Left from the
  first control goes back to it.

Coming back up to a row lands on the tile, not on its links. Every link on a
shelf's card is still one more press on the way down, so leave out those its
held preview already offers.

## The player

Every input shares one arrangement, the deck (`lib/ui/pages/player/deck/`). From
Play, Up goes to the timeline and Down opens the episodes. The heading has
nothing to focus: closing is Back's. Panels are a sidebar the picture makes room
for, and the controls step aside while one is open. To see it without a television, use `tool/player_preview/`.

## Sizing

- Text scales by 1.15 through `MediaQuery`, so measure rows with
  `MediaQuery.textScalerOf`, as for large text. Headings start smaller.
- Controls are 48 tall (`context.density`).
- The shell and a page's usual gutter keep it clear of overscan. Anything
  outside the shell, such as the player, pads by `context.overscan` or
  `context.clearOfEdges(inset)`; backgrounds and artwork may run through.
- Leave that much between a control and what is beside it. Rows of a sidebar are
  `context.focusStyle.rowGap` apart.
- A selection pill takes `pillGlide(context)` to move, so it lands with the ring.
- `HeroFrame` is at most 60% of the window unless its content is taller. Keep
  the copy short enough that the next row shows.
- A focused control draws `context.focusStyle.reach` outside its bounds. A
  scroll view with controls flush to its sides should be a `FocusScroll`.

## Controls

- Use `Interactive` or components built on it. Focus is drawn and scrolled to
  centrally, and a control that turns off while focused keeps focus.
- `STextField` raises the keyboard on Select, not on focus.
- A held preview starts on its first enabled action; Up from there reaches the
  card, which opens the details.
- `AdaptiveMenu`, `ActionMenu` and `SSelect` open as a dialog on the current
  choice.

## Testing

`test/support/tv.dart` pumps a widget as the app would show it on a television.

```dart
testWidgets('the title page works with a remote', (tester) async {
  await pumpTv(tester, const TitlePage(route: route), overrides: overrides);
  expect(focusedLabel(), 'Play');
  await press(tester, Remote.down);
  expectFocusVisible();
  await expectRemoteReachesAll(tester);
});
```

`expectRemoteReachesAll` tries every direction from every control, so give fakes
short lists. It fails on lost or hidden focus, controls out of reach and traps.
Pass `page: false` to pump a whole `AppShell`. Call `loadTvFonts` first in a test
of what text fits. In a text field, press Select
before entering text.
