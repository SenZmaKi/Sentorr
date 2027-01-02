import 'package:flutter/material.dart';

import '../../shared/picture_in_picture.dart';

/// One player command: how the legend writes it ([caps]) and which keys it
/// lights on the keyboard ([keys], ids from `shortcut_keyboard.dart`).
typedef PlayerShortcut = ({String action, List<String> caps, Set<String> keys});

/// What [PlayerShortcuts] handles, grouped for reading; keep the two in step.
/// Those that need the picture are left out where it is on another device.
List<(String, List<PlayerShortcut>)> _groups({required bool picture}) => [
  (
    'Playback',
    [
      (action: 'Play or pause', caps: ['Space', 'K'], keys: {'space', 'k'}),
      (action: 'Back or forward 10 s', caps: ['J', 'L'], keys: {'j', 'l'}),
      (
        action: 'Back or forward 5 s',
        caps: ['←', '→'],
        keys: {'left', 'right'},
      ),
      (
        action: 'Jump to 0–90%',
        caps: ['0–9'],
        keys: {'0', '1', '2', '3', '4', '5', '6', '7', '8', '9'},
      ),
      (
        action: 'Start or end, on the timeline',
        caps: ['Home', 'End'],
        keys: {},
      ),
      (action: 'Playback speed', caps: ['R'], keys: {'r'}),
      if (picture) (action: 'Sleep timer', caps: ['Z'], keys: {'z'}),
      (action: 'Slower or faster', caps: ['<', '>'], keys: {'shift', ',', '.'}),
      if (picture)
        (action: 'Frame by frame (paused)', caps: [',', '.'], keys: {',', '.'}),
      (
        action: 'Next, or restart then previous',
        caps: ['Shift N', 'Shift P'],
        keys: {'shift', 'n', 'p'},
      ),
    ],
  ),
  (
    'Sound and captions',
    [
      (action: 'Volume up or down', caps: ['↑', '↓'], keys: {'up', 'down'}),
      (action: 'Audio tracks', caps: ['A'], keys: {'a'}),
      (action: 'Subtitle tracks', caps: ['V'], keys: {'v'}),
      (action: 'Mute', caps: ['M'], keys: {'m'}),
      (action: 'Captions on or off', caps: ['C'], keys: {'c'}),
    ],
  ),
  (
    'View',
    [
      if (picture) (action: 'Full screen', caps: ['F'], keys: {'f'}),
      if (picture) (action: 'Fit, fill or stretch', caps: ['W'], keys: {'w'}),
      (action: 'Mini player', caps: ['I'], keys: {'i'}),
      (action: 'Settings', caps: ['S'], keys: {'s'}),
      if (picture)
        (action: 'Take screenshot', caps: ['Shift S'], keys: {'shift', 's'}),
      if (picture && PictureInPicture.instance.supported)
        (action: 'Pop out', caps: ['O'], keys: {'o'}),
      (
        action: picture ? 'Close playback' : 'Stop on the other device',
        caps: ['Shift X'],
        keys: {'shift', 'x'},
      ),
      (action: 'Episodes', caps: ['Q'], keys: {'q'}),
      (action: 'Reviews', caps: ['E'], keys: {'e'}),
      if (picture) (action: 'Stats for nerds', caps: ['D'], keys: {'d'}),
      if (picture) (action: 'Torrents', caps: ['T'], keys: {'t'}),
      (action: 'Keyboard shortcuts', caps: ['?'], keys: {'shift', '/'}),
      (
        action: picture
            ? 'Close panel, leave full screen, then dock'
            : 'Close panel, then dock',
        caps: ['Esc'],
        keys: {'esc'},
      ),
    ],
  ),
];

/// The shortcuts there are for one kind of playback.
class ShortcutMap {
  ShortcutMap._({required bool picture}) : groups = _groups(picture: picture);

  static final here = ShortcutMap._(picture: true);
  static final elsewhere = ShortcutMap._(picture: false);

  final List<(String, List<PlayerShortcut>)> groups;

  late final _byKey = () {
    final all = [for (final (_, shortcuts) in groups) ...shortcuts];
    return {
      for (final key in {for (final s in all) ...s.keys})
        key: {
          for (final s in all)
            if (s.keys.contains(key)) s,
        },
    };
  }();

  /// The shortcuts that use [key], null when none do; the same set each time,
  /// so lighting a key already lit notifies nobody.
  Set<PlayerShortcut>? on(String key) => _byKey[key];
}

/// Glyphs printed on bound caps, as media keys carry theirs.
const keyGlyphs = <String, IconData>{
  'space': Icons.play_arrow_rounded,
  'k': Icons.play_arrow_rounded,
  'j': Icons.replay_10_rounded,
  'l': Icons.forward_10_rounded,
  'm': Icons.volume_off_rounded,
  'c': Icons.closed_caption_outlined,
  'f': Icons.fullscreen_rounded,
  'w': Icons.aspect_ratio_rounded,
  'i': Icons.picture_in_picture_alt_rounded,
  'q': Icons.video_library_outlined,
  'e': Icons.rate_review_outlined,
  't': Icons.swap_horiz_rounded,
  'n': Icons.skip_next_rounded,
  'p': Icons.skip_previous_rounded,
};

/// Legends drawn as icons, since not every face carries these glyphs.
const capIcons = <String, IconData>{
  '←': Icons.arrow_left_rounded,
  '→': Icons.arrow_right_rounded,
  '↑': Icons.arrow_drop_up_rounded,
  '↓': Icons.arrow_drop_down_rounded,
  '⌫': Icons.backspace_outlined,
};

/// The shortcuts lit by whatever key or legend row is hovered or tapped.
typedef LitShortcuts = ValueNotifier<Set<PlayerShortcut>>;
