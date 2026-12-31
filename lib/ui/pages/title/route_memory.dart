import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../components/interactive.dart';
import '../../components/remote/focus_item.dart';
import '../../components/remote/focus_reveal.dart';
import '../../components/remote/focus_targets.dart';
import '../../shared/layout/adaptive.dart';
import '../../shared/title_route.dart';

/// Where a remote's focus was: a control by its section, its item in a row
/// or list, and its name.
typedef _Place = ({Object? section, Object? item, String? label});

class _Left {
  _Place? place;
  double scroll = 0;
  final state = <String, Object?>{};
}

/// What was left of each open route, gone with the route itself.
final _left = Expando<_Left>('Left routes');

/// Lets a TV remote come back to a title or person page as it left it. A
/// page is taken down while another is stacked on it, so Back builds it
/// anew: this finds the control that was opened, scrolling and waiting for
/// it to load, unless the viewer presses something first. Pages keep what
/// they were showing with [write]. Inert for touch and pointer.
class RouteMemory extends StatefulWidget {
  const RouteMemory({
    super.key,
    required this.route,
    required this.scroll,
    required this.child,
  });

  final OpenRoute route;

  /// The page's own scrolling.
  final ScrollController scroll;
  final Widget child;

  static RouteMemoryState? maybeOf(BuildContext context) =>
      context.findAncestorStateOfType<RouteMemoryState>();

  /// What was kept under [key] when this page was last shown.
  static T? read<T>(BuildContext context, String key) =>
      maybeOf(context)?._recall<T>(key);

  static void write(BuildContext context, String key, Object? value) =>
      maybeOf(context)?._keep(key, value);

  @override
  State<RouteMemory> createState() => RouteMemoryState();
}

class RouteMemoryState extends State<RouteMemory> {
  /// Frames to look for what was left, some four seconds.
  static const _patience = 240;

  final _sections = <Object, _RouteSectionState>{};
  late final _memory = _left[widget.route] ??= _Left();
  bool _remote = false;
  int _frames = 0;

  /// Frames it has stayed in place since it was found, and how many are
  /// enough: what is above it may still be loading.
  int _steady = 0;
  static const _enough = 20;

  /// What to go back to, until it is found or given up on.
  _Place? _sought;

  /// Whether a button was pressed since the page was shown, after which it
  /// moves focus nowhere on its own.
  bool get touched => _touched;
  bool _touched = false;

  /// The page is one come back to, rather than one opened by a link.
  bool get returning => _returning;
  bool _returning = false;

  T? _recall<T>(String key) =>
      _remote && _memory.state[key] is T ? _memory.state[key] as T : null;

  void _keep(String key, Object? value) {
    if (_remote) _memory.state[key] = value;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final remote = context.input == InputMode.remote;
    if (remote == _remote) return;
    _remote = remote;
    if (!remote) return _forget();
    FocusManager.instance.addListener(_focusMoved);
    HardwareKeyboard.instance.addHandler(_pressed);
    widget.scroll.addListener(_scrolled);
    _sought = _memory.place;
    _returning = _sought != null;
    if (_returning) _later();
  }

  void _forget() {
    FocusManager.instance.removeListener(_focusMoved);
    HardwareKeyboard.instance.removeHandler(_pressed);
    widget.scroll.removeListener(_scrolled);
    _sought = null;
  }

  @override
  void dispose() {
    if (_remote) _forget();
    super.dispose();
  }

  bool _pressed(KeyEvent e) {
    if (e is KeyDownEvent) {
      _touched = true;
      _sought = null;
    }
    return false;
  }

  void _scrolled() {
    if (_sought == null && widget.scroll.hasClients) {
      _memory.scroll = widget.scroll.offset;
    }
  }

  void _focusMoved() {
    if (_sought != null) return;
    final node = FocusManager.instance.primaryFocus;
    final place = node == null || node is FocusScopeNode ? null : _of(node);
    if (place != null) _memory.place = place;
  }

  /// Names [node]; null when it is not on this page.
  _Place? _of(FocusNode node) {
    final at = node.context;
    if (at == null || !at.mounted || RouteMemory.maybeOf(at) != this) {
      return null;
    }
    return (
      section: at.findAncestorStateOfType<_RouteSectionState>()?.widget.id,
      item: FocusItemState.maybeOf(at)?.widget.id,
      label: at.findAncestorWidgetOfExactType<Interactive>()?.semanticLabel,
    );
  }

  void _later() => WidgetsBinding.instance
    ..addPostFrameCallback((_) => _seek())
    ..scheduleFrame();

  void _seek() {
    final sought = _sought;
    if (!mounted || sought == null) return;
    final found = _find(sought);
    if (_frames++ > _patience || _steady >= _enough) {
      _sought = null;
      return;
    }
    if (found == null) {
      _steady = 0;
      _scrollTowards(sought);
    } else if (!found.hasPrimaryFocus) {
      // Again if the page's own first focus comes between.
      found.requestFocus();
    } else if (_inView(found)) {
      _steady++;
    } else if (widget.scroll.hasClients &&
        !widget.scroll.position.isScrollingNotifier.value) {
      // What is above it went on loading and pushed it away.
      revealFocused(found.context!);
    }
    _later();
  }

  FocusNode? _find(_Place sought) {
    FocusNode? item;
    for (final node
        in scopeAround(context)?.traversalDescendants ?? const <FocusNode>[]) {
      if (!isFocusTarget(node)) continue;
      final place = _of(node);
      if (place == null) continue;
      if (place == sought) return node;
      // Its name may have changed, e.g. to "Unwatched".
      if (sought.item != null &&
          place.section == sought.section &&
          place.item == sought.item) {
        item ??= FocusItemState.maybeOf(node.context!)?.target;
      }
    }
    return item;
  }

  void _scrollTowards(_Place sought) {
    final section = _sections[sought.section];
    // Not built, or kept while out of the window.
    if (section == null || layoutRect(section.context).isEmpty) {
      // The page lays its sections out as they near the window.
      if (!widget.scroll.hasClients) return;
      final p = widget.scroll.position;
      final to = _memory.scroll.clamp(p.minScrollExtent, p.maxScrollExtent);
      if (to != p.pixels) p.jumpTo(to);
      return;
    }
    // A row builds its tiles as they near its edge: looks along it, and
    // from its start again as more of it loads.
    final row = _rowIn(section.context);
    if (row == null || !row.hasContentDimensions) return;
    row.jumpTo(
      row.pixels >= row.maxScrollExtent
          ? row.minScrollExtent
          : (row.pixels + row.viewportDimension * 0.8).clamp(
              row.minScrollExtent,
              row.maxScrollExtent,
            ),
    );
  }

  bool _inView(FocusNode node) {
    final rect = focusRect(node), page = layoutRect(context);
    return rect.top >= page.top - 1 && rect.bottom <= page.bottom + 1;
  }

  ScrollPosition? _rowIn(BuildContext section) {
    ScrollPosition? row;
    void visit(Element element) {
      if (row != null) return;
      if (element is StatefulElement) {
        if (element.state case ScrollableState(:final position)
            when position.axis == Axis.horizontal) {
          row = position;
          return;
        }
      }
      element.visitChildren(visit);
    }

    section.visitChildElements(visit);
    return row;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Names a part of the page for its [RouteMemory], as the same title or
/// person may be in several.
class RouteSection extends StatefulWidget {
  const RouteSection({super.key, required this.id, required this.child});

  final Object id;
  final Widget child;

  @override
  State<RouteSection> createState() => _RouteSectionState();
}

class _RouteSectionState extends State<RouteSection> {
  RouteMemoryState? _memory;

  @override
  void initState() {
    super.initState();
    _memory = RouteMemory.maybeOf(context);
    _memory?._sections[widget.id] = this;
  }

  @override
  void dispose() {
    if (_memory?._sections[widget.id] == this) {
      _memory!._sections.remove(widget.id);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
