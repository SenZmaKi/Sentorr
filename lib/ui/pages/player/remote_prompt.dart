import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../components/remote/focus_targets.dart';
import 'player_remote.dart';
import 'remote_scope.dart';

/// How a prompt enters its corner: fading in with a slight slide from the edge.
Widget promptTransition(Widget child, Animation<double> a) => FadeTransition(
  opacity: a,
  child: SlideTransition(
    position: Tween(begin: const Offset(0.04, 0), end: Offset.zero).animate(a),
    child: child,
  ),
);

/// Something offered over the picture for a while: Skip intro, Up next. With
/// a remote its main control takes focus so Select acts on it, but only from
/// the bare picture, and only once it has been there long enough to have been
/// seen: until then Select still plays and pauses, as it did when pressed.
class RemotePrompt extends StatefulWidget {
  const RemotePrompt({
    super.key,
    required this.id,
    required this.onDecline,
    required this.child,
  });

  /// What is offered; null while nothing is.
  final Object? id;

  /// Back was pressed on it.
  final VoidCallback onDecline;
  final Widget child;

  static const seen = Duration(milliseconds: 700);

  @override
  State<RemotePrompt> createState() => _RemotePromptState();
}

class _RemotePromptState extends State<RemotePrompt> implements RemoteOffer {
  final _node = FocusNode(
    debugLabel: 'Prompt',
    canRequestFocus: false,
    skipTraversal: true,
  );
  PlayerRemote? _remote;
  Timer? _wait;
  Object? _declined;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final remote = PlayerRemoteScope.maybeOf(context);
    if (remote == _remote) return;
    _release();
    _remote = remote?..picture.addListener(_offerSoon);
    _offerSoon();
  }

  @override
  void didUpdateWidget(RemotePrompt old) {
    super.didUpdateWidget(old);
    if (old.id != widget.id) _offerSoon();
  }

  void _release() {
    _wait?.cancel();
    final remote = _remote;
    if (remote == null) return;
    remote.picture.removeListener(_offerSoon);
    if (remote.offer == this) remote.offer = null;
  }

  @override
  void dispose() {
    _release();
    _node.dispose();
    super.dispose();
  }

  void _offerSoon() {
    _wait?.cancel();
    final remote = _remote, id = widget.id;
    if (remote == null) return;
    if (id == null) {
      if (remote.offer == this) remote.offer = null;
      return;
    }
    remote.offer = this;
    if (id == _declined || !remote.picture.hasPrimaryFocus) return;
    _wait = Timer(RemotePrompt.seen, () {
      if (!mounted) return;
      if (remote.idle) {
        _main?.requestFocus();
      } else if (remote.picture.hasPrimaryFocus) {
        // A dialog or a scrub is in the way for now.
        _offerSoon();
      }
    });
  }

  Iterable<FocusNode> get _controls =>
      _node.traversalDescendants.where(isFocusTarget);

  /// The lowest of its controls, then the first: Play now rather than the
  /// card's Dismiss above it, and Skip rather than the cross beside it.
  FocusNode? get _main {
    FocusNode? main;
    for (final node in _controls) {
      if (main == null) {
        main = node;
        continue;
      }
      final a = focusRect(node), b = focusRect(main);
      if (a.center.dy > b.center.dy + 1 ||
          (a.center.dy > b.center.dy - 1 && a.left < b.left)) {
        main = node;
      }
    }
    return main;
  }

  @override
  bool get hasFocus => _node.hasFocus;

  @override
  bool leadsOn(int direction) {
    final focused = _controls.where((n) => n.hasPrimaryFocus).firstOrNull;
    return focused != null &&
        nextInDirection(
              focusRect(focused),
              _controls.where((n) => n != focused),
              direction < 0
                  ? TraversalDirection.left
                  : TraversalDirection.right,
            ) !=
            null;
  }

  @override
  void decline() {
    _declined = widget.id;
    _remote?.picture.requestFocus();
    widget.onDecline();
  }

  @override
  Widget build(BuildContext context) =>
      Focus(focusNode: _node, includeSemantics: false, child: widget.child);
}
