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
with a tile as others come and go. Its header action is reached with Up from its
own tiles; Down from the row above goes straight to the tiles.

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
`FocusNode.focusInDirection` follows the same rules.

## Sizing

- Text scales by 1.15 through `MediaQuery`, so measure rows with
  `MediaQuery.textScalerOf`, as for large text. Headings start smaller.
- Controls are 48 tall (`context.density`).
- The shell and a page's usual gutter keep it clear of overscan. Anything
  outside the shell, such as the player, pads by `context.overscan` or
  `context.clearOfEdges(inset)`; backgrounds and artwork may run through.
- `HeroFrame` is at most 60% of the window unless its content is taller. Keep
  the copy short enough that the next row shows.
- A focused control draws `context.focusStyle.reach` outside its bounds. A
  scroll view with controls flush to its sides should be a `FocusScroll`.

## Controls

- Use `Interactive` or components built on it. Focus is drawn and scrolled to
  centrally, and a control that turns off while focused keeps focus.
- `STextField` raises the keyboard on Select, not on focus.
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
Pass `page: false` to pump a whole `AppShell`. In a text field, press Select
before entering text.
