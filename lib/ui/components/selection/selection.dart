import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Something to do with everything selected.
class SelectionAction {
  const SelectionAction(
    this.label, {
    required this.icon,
    required this.run,
    this.destructive = false,
  });

  final String label;
  final IconData icon;
  final bool destructive;

  /// Asks first where it must; false when the viewer thought better of it,
  /// which keeps the selection. It looks again at what it is about to
  /// change once they answered.
  final Future<bool> Function(BuildContext context) run;
}

/// The actions that apply to the items [ids], watching their state.
typedef SelectionActions = List<SelectionAction> Function(
  WidgetRef ref,
  Set<String> ids,
);

/// What is selected on one surface, and what can be.
class SelectionController extends ChangeNotifier {
  Object? _owner, _group;
  List<String> _ids = const [];
  Set<String> _known = const {};
  SelectionActions? _actions;

  Set<String> _selected = const {};
  String? _anchor;
  bool _active = false;

  /// Taps select rather than open while true, even with nothing selected.
  bool get active => _active;
  Set<String> get selected => _selected;

  /// What can be selected, in the order shown.
  List<String> get ids => _ids;
  SelectionActions? get actions => _actions;
  bool get all => _ids.isNotEmpty && _selected.length == _ids.length;

  bool selectable(String? id) => _known.contains(id);

  /// Takes what [owner] now shows. Items gone leave the selection, which
  /// ends when that was all of it or when [group] changes, e.g. to another
  /// tab.
  void offer(
    Object owner, {
    required Object group,
    required List<String> ids,
    required SelectionActions actions,
  }) {
    _owner = owner;
    _actions = actions;
    final other = _group != group;
    _group = group;
    if (!other && listEquals(ids, _ids)) return;
    _ids = List.unmodifiable(ids);
    _known = ids.toSet();
    final left = other ? const <String>{} : _selected.intersection(_known);
    if (_active && (other || (_selected.isNotEmpty && left.isEmpty))) {
      _end();
    } else {
      _selected = left;
    }
    _tell();
  }

  /// [owner] is gone, and what it showed with it.
  void withdraw(Object owner) {
    if (!identical(_owner, owner)) return;
    _owner = _group = _actions = null;
    _ids = const [];
    _known = const {};
    _end();
    _tell();
  }

  void start() {
    if (_active || _ids.isEmpty) return;
    _active = true;
    notifyListeners();
  }

  void toggle(String id) {
    if (!selectable(id)) return;
    _active = true;
    _anchor = id;
    _selected = _selected.contains(id)
        ? ({..._selected}..remove(id))
        : {..._selected, id};
    notifyListeners();
  }

  /// Selects everything from the item last toggled to [id].
  void extend(String id) {
    final from = _ids.indexOf(_anchor ?? ''), to = _ids.indexOf(id);
    if (to < 0) return;
    if (from < 0 || !_active) return toggle(id);
    _selected = {
      ..._selected,
      ...from < to ? _ids.sublist(from, to + 1) : _ids.sublist(to, from + 1),
    };
    notifyListeners();
  }

  /// Selects everything, or nothing when everything already is.
  void toggleAll() {
    _selected = all ? const {} : _known;
    notifyListeners();
  }

  void clear() {
    if (!_active) return;
    _end();
    notifyListeners();
  }

  void _end() {
    _active = false;
    _selected = const {};
    _anchor = null;
  }

  bool _disposed = false;

  /// Tells listeners what [offer] or [withdraw] changed, once this frame is
  /// done: they are asked while building.
  void _tell() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!_disposed) notifyListeners();
  });

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// Hands a surface's [SelectionController] to what it shows.
class SelectionScope extends InheritedNotifier<SelectionController> {
  const SelectionScope({
    super.key,
    required SelectionController controller,
    required super.child,
  }) : super(notifier: controller);

  /// Follows the selection; null outside a surface that has one.
  static SelectionController? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SelectionScope>()?.notifier;

  static SelectionController? read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<SelectionScope>()?.notifier;
}

/// The surface now selecting, which takes Back before the app shell does.
final activeSelectionProvider = NotifierProvider<ActiveSelection, Object?>(
  ActiveSelection.new,
);

class ActiveSelection extends Notifier<Object?> {
  @override
  Object? build() => null;

  void claim(Object surface, bool active) {
    if (!ref.mounted) return;
    if (active) {
      state = surface;
    } else if (identical(state, surface)) {
      state = null;
    }
  }
}

/// Names what [child] shows for selecting: its [ids] in order and what can
/// be done with them. Goes inside a SelectionHost; inert without one.
class SelectionSource extends StatefulWidget {
  const SelectionSource({
    super.key,
    required this.group,
    required this.ids,
    required this.actions,
    required this.child,
  });

  /// What the items belong to; another ends the selection.
  final Object group;
  final List<String> ids;
  final SelectionActions actions;
  final Widget child;

  @override
  State<SelectionSource> createState() => _SelectionSourceState();
}

class _SelectionSourceState extends State<SelectionSource> {
  SelectionController? _controller;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _controller = SelectionScope.read(context);
    _offer();
  }

  @override
  void didUpdateWidget(SelectionSource old) {
    super.didUpdateWidget(old);
    _offer();
  }

  void _offer() {
    _controller?.offer(
      this,
      group: widget.group,
      ids: widget.ids,
      actions: widget.actions,
    );
  }

  @override
  void dispose() {
    _controller?.withdraw(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
