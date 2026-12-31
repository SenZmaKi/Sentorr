import 'package:flutter/widgets.dart';

import 'focus_group.dart';
import 'focus_targets.dart';
import 'remote_controller.dart';

/// A page, dialog or sheet as a TV remote sees it: it remembers what had
/// focus and returns to it whenever it is [active] again, and puts first
/// focus on its [InitialFocus]. The app shell and shared dialogs already
/// provide one; pages only add an [InitialFocus].
class PageFocus extends StatefulWidget {
  const PageFocus({
    super.key,
    this.active = true,
    this.autofocus = false,
    required this.child,
  });

  /// Shown, with no other page over it.
  final bool active;

  /// Without an [InitialFocus], focus the first control instead.
  final bool autofocus;
  final Widget child;

  @override
  State<PageFocus> createState() => PageFocusState();
}

class PageFocusState extends State<PageFocus> {
  RemoteController? _remote;
  final _initial = <_InitialFocusState>[];

  FocusNode? _last;
  FocusGroupState? _lastGroup;
  Rect _lastRect = Rect.zero;

  /// What this page focused by itself, which better content may take over.
  FocusNode? _placed;
  bool _waiting = false;
  bool _ticking = false;
  int _frames = 0;

  static PageFocusState? maybeOf(BuildContext context) =>
      context.findAncestorStateOfType<PageFocusState>();

  bool get active => widget.active;

  /// Whether anything on this page has been focused.
  bool get visited => _last != null;
  FocusScopeNode? get scope => scopeAround(context);

  /// Whether the page can be focused at all, not covered or on its way out.
  bool get reachable {
    final around = Focus.maybeOf(
      context,
      scopeOk: true,
      createDependency: false,
    );
    return around != null &&
        around.descendantsAreFocusable &&
        around.ancestors.every((a) => a.descendantsAreFocusable);
  }

  FocusScopeNode? get route => switch (scope) {
    final scope? => routeScopeOf(scope),
    null => null,
  };

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final remote = RemoteController.maybeOf(context);
    if (remote == _remote) return;
    _remote?.pages.remove(this);
    _remote = remote?..pages.add(this);
    if (widget.active) _await();
  }

  @override
  void didUpdateWidget(PageFocus oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !oldWidget.active) _await();
  }

  @override
  void dispose() {
    _remote?.pages.remove(this);
    super.dispose();
  }

  void note(FocusNode node) {
    _last = node;
    _lastGroup = groupsAround(node).where((g) => g.indexed).firstOrNull;
    _lastRect = focusRect(node);
    if (node != _placed) _placed = null;
  }

  /// The viewer moved: whatever was placed is now theirs.
  void settled() => _placed = null;

  void _await() {
    if (_remote == null) return;
    _waiting = true;
    _frames = 0;
    if (!_ticking) _again();
  }

  /// Looks again with each frame, as content arrives. Only the first few,
  /// while focus leaves the page before, are asked for.
  void _again() {
    _ticking = true;
    WidgetsBinding.instance.addPostFrameCallback(_tick);
    if (_frames++ < 3) WidgetsBinding.instance.scheduleFrame();
  }

  void _tick(Duration _) {
    _ticking = false;
    if (!mounted || !_waiting || !widget.active) return;
    if (_free) {
      if (enter() && _pendingInitial == null) _waiting = false;
    } else if (_primary is! FocusScopeNode && _here) {
      // The viewer has chosen for themselves.
      _waiting = false;
    }
    if (_waiting) _again();
  }

  FocusNode? get _primary => FocusManager.instance.primaryFocus;

  /// Focus is on this page, or on nothing in particular in its route.
  bool get _here {
    final primary = _primary;
    return primary != null && routeScopeOf(primary) == route;
  }

  /// Nothing has focus that was chosen by the viewer.
  bool get _free {
    if (!reachable) return false;
    final primary = _primary;
    if (primary == null || !primary.canRequestFocus) return true;
    if (primary == _placed || primary == _remote?.handedOver) return true;
    return primary is FocusScopeNode && _here;
  }

  /// The latest [InitialFocus], when it has yet to be focused.
  _InitialFocusState? get _pendingInitial {
    final latest = _initial.where((i) => i.widget.enabled).lastOrNull;
    return latest == null || latest.target == _placed ? null : latest;
  }

  /// Focuses what this page had, what took its place, or its first focus.
  /// False when there is nothing to focus yet.
  bool enter() {
    final last = _last;
    if (last != null && (_placed == null || _primary != _placed)) {
      if (isFocusTarget(last) && _owns(last)) return _focus(last);
      final group = _lastGroup;
      if (group != null && group.mounted && group.recover()) return true;
    }
    for (final initial in _initial.reversed) {
      final target = initial.widget.enabled ? initial.target : null;
      if (target != null) return _place(target);
    }
    if (last != null) {
      final near = closestTo(_lastRect, _targets);
      if (near != null) return _focus(near);
    }
    if (!widget.autofocus) return false;
    final placed = _placed;
    if (placed != null && isFocusTarget(placed)) return _place(placed);
    final first = firstInReading(_targets);
    return first != null && _place(first);
  }

  /// [gone] was removed: focuses what took its place in its group, if this
  /// page last had it.
  bool recoverIn(FocusNode gone) {
    final group = _lastGroup;
    return gone == _last &&
        widget.active &&
        group != null &&
        group.mounted &&
        group.recover();
  }

  /// Focuses something of this page, whatever it is.
  bool enterAnyhow() {
    if (enter()) return true;
    final view = layoutRect(context);
    final targets = _targets.toList();
    final first =
        firstInReading(targets.where((n) => focusRect(n).overlaps(view))) ??
        firstInReading(targets);
    return first != null && _focus(first);
  }

  bool _focus(FocusNode node) {
    node.requestFocus();
    return true;
  }

  bool _place(FocusNode node) {
    if (node == _placed && node.hasPrimaryFocus) return true;
    _placed = node;
    _last = null;
    return _focus(node);
  }

  bool _owns(FocusNode node) => maybeOf(node.context!) == this;

  Iterable<FocusNode> get _targets =>
      scope?.traversalDescendants.where((n) => isFocusTarget(n) && _owns(n)) ??
      const [];

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Names what a page focuses first with a TV remote: the first control in
/// [child], as soon as there is one, including when it loads late. It never
/// takes focus from something the viewer moved to, and a page returned to
/// goes to what it had instead. When there are several, the latest to be
/// built wins, so a loading state may name one and its content another.
class InitialFocus extends StatefulWidget {
  const InitialFocus({super.key, this.enabled = true, required this.child});

  final bool enabled;
  final Widget child;

  @override
  State<InitialFocus> createState() => _InitialFocusState();
}

class _InitialFocusState extends State<InitialFocus> {
  PageFocusState? _page;

  @override
  void initState() {
    super.initState();
    _page = PageFocusState.maybeOf(context);
    _page?._initial.add(this);
    if (widget.enabled) _page?._await();
  }

  @override
  void didUpdateWidget(InitialFocus oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.enabled && !oldWidget.enabled) _page?._await();
  }

  @override
  void dispose() {
    _page?._initial.remove(this);
    super.dispose();
  }

  FocusNode? get target => firstInReading(
    _page!._targets.where(
      (n) => n.context!.findAncestorStateOfType<_InitialFocusState>() == this,
    ),
  );

  @override
  Widget build(BuildContext context) => widget.child;
}
