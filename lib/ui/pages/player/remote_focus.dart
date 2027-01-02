import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../components/remote/focus_targets.dart';
import 'bar_visibility.dart';

/// Controls of the bar that focus is sent to by name.
enum RemoteSpot { play, episodes, settings, torrents }

/// Keeps a TV remote's focus on something visible in the player. The bars
/// are built only while they show, so their controls are found by place
/// rather than remembered.
class RemoteFocus {
  RemoteFocus({
    required this.picture,
    required this.isOpen,
    required this.controlsShown,
    this.hasPicture = true,
  }) {
    FocusManager.instance.addListener(_moved);
  }

  /// The player's own focus, around everything in it.
  final FocusNode picture;

  /// Whether focus belongs to the picture and its controls, rather than to
  /// the app beneath or something over them.
  final bool Function() isOpen;
  final bool Function() controlsShown;

  /// Without one, focus never rests on it while there are controls.
  final bool hasPicture;

  final seekBar = FocusNode(debugLabel: 'Seek bar');

  /// Around the bar's row of buttons, beneath which are the episodes.
  final buttons = _around('Player buttons');
  final spots = {
    for (final spot in RemoteSpot.values) spot: _around('Player ${spot.name}'),
  };

  static FocusNode _around(String label) =>
      FocusNode(debugLabel: label, canRequestFocus: false, skipTraversal: true);

  int _asked = 0;
  bool _settling = false, _disposed = false;

  /// Focus is on its way somewhere: asked for, but not there yet.
  bool _onItsWay = false;

  /// Focus was last on something in the player other than the picture.
  bool _away = false;

  void dispose() {
    _disposed = true;
    FocusManager.instance.removeListener(_moved);
    seekBar.dispose();
    buttons.dispose();
    for (final node in spots.values) {
      node.dispose();
    }
  }

  /// The control at [spot], if it is there to focus.
  FocusNode? at(RemoteSpot spot) {
    final around = spots[spot]!;
    return around.context?.mounted == true
        ? around.traversalDescendants.where(isFocusTarget).firstOrNull
        : null;
  }

  /// Where the control last focused was. The bars are rebuilt as they show, so
  /// it is known by its place.
  Rect? _left;

  /// The control the bars were left on, or what now stands closest to it.
  FocusNode? get lastUsed {
    final left = _left;
    return left == null
        ? null
        : closestTo(
            left,
            picture.traversalDescendants.where(
              (n) => _isButton(n) && isFocusTarget(n),
            ),
          );
  }

  /// Starts over from Play, as for another video.
  void forget() => _left = null;

  /// Whether [node] is a control of the bars, other than the seek bar, which
  /// the bare picture already stands in for.
  bool _isButton(FocusNode node) =>
      node != seekBar &&
      node.context?.findAncestorWidgetOfExactType<BarVisibility>() != null;

  /// Focuses [target] once it is there, as controls just called up are a
  /// frame or two later. The latest call wins.
  void to(FocusNode? Function() target) {
    final ask = ++_asked;
    void attempt(int left) {
      if (_disposed || ask != _asked) return;
      _onItsWay = false;
      if (!isOpen()) return;
      final node = target();
      if (node != null && _reachable(node)) {
        if (node.hasPrimaryFocus) return;
        _onItsWay = true;
        node.requestFocus();
        // Focus is applied in a microtask, just queued ahead of this one.
        scheduleMicrotask(() => _onItsWay = false);
        return settle();
      }
      if (left == 0) return settle();
      _onItsWay = true;
      WidgetsBinding.instance
        ..addPostFrameCallback((_) => attempt(left - 1))
        ..scheduleFrame();
    }

    attempt(4);
  }

  void _moved() {
    final primary = FocusManager.instance.primaryFocus;
    if (_holds(primary)) {
      _away = true;
      if (_isButton(primary!)) {
        final place = focusRect(primary);
        if (!place.isEmpty) _left = place;
      }
    } else if (primary == picture) {
      _away = false;
    }
    settle();
  }

  bool _holds(FocusNode? node) =>
      node != null &&
      node is! FocusScopeNode &&
      node.context?.mounted == true &&
      node.ancestors.contains(picture) &&
      _reachable(node);

  static bool _reachable(FocusNode node) =>
      node.canRequestFocus &&
      node.ancestors.every((a) => a.descendantsAreFocusable);

  /// Finds focus a place when what had it went away: another control while
  /// they show, else the picture.
  void settle() {
    if (_settling || _disposed) return;
    _settling = true;
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        _settling = false;
        if (_disposed || _onItsWay || !isOpen()) return;
        final primary = FocusManager.instance.primaryFocus;
        if (primary == picture && hasPicture || _holds(primary)) return;
        final play = (_away || !hasPicture) && controlsShown()
            ? at(RemoteSpot.play)
            : null;
        (play != null && _reachable(play) ? play : picture).requestFocus();
      })
      ..scheduleFrame();
  }
}
