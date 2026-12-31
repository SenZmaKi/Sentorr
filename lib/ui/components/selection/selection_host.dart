import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/layout/adaptive.dart';
import '../remote/remote.dart';
import 'selection.dart';
import 'selection_bar.dart';
import 'selection_item.dart';

/// A surface whose rows can be selected together: it holds the selection
/// and shows its action bar beneath [child] while selecting, so the bar
/// covers no row. Back and Escape leave selecting before they leave the
/// page, and so does the page being covered or left.
class SelectionHost extends ConsumerStatefulWidget {
  const SelectionHost({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<SelectionHost> createState() => _SelectionHostState();
}

class _SelectionHostState extends ConsumerState<SelectionHost> {
  final _controller = SelectionController();
  final _bar = FocusNode(
    debugLabel: 'Selection bar',
    canRequestFocus: false,
    skipTraversal: true,
  );
  late final ActiveSelection _shell;
  bool _active = false;

  /// The row focus came to the bar from, for it to go back to.
  FocusNode? _row;

  @override
  void initState() {
    super.initState();
    _shell = ref.read(activeSelectionProvider.notifier);
    _controller.addListener(_changed);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!TickerMode.valuesOf(context).enabled && _controller.active) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _controller.clear();
      });
    }
  }

  void _changed() {
    if (_controller.active == _active) return;
    if (!_controller.active && _bar.hasFocus) {
      if (_row?.context?.mounted ?? false) _row!.requestFocus();
      _row = null;
    }
    setState(() => _active = _controller.active);
    _shell.claim(this, _active);
  }

  @override
  void dispose() {
    final shell = _shell, active = _active;
    if (active) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => shell.claim(this, false),
      );
    }
    _controller.dispose();
    _bar.dispose();
    super.dispose();
  }

  static SelectionItem? _rowOf(FocusNode? node) =>
      node?.context?.findAncestorWidgetOfExactType<SelectionItem>();

  /// Right goes to the next row along as ever, then to the bar: with a
  /// remote it would otherwise be past every row below.
  void _right() {
    final from = FocusManager.instance.primaryFocus;
    if (from == null) return;
    final moved = from.focusInDirection(TraversalDirection.right);
    if (_rowOf(from) == null) return;
    // Focus moves in a microtask of its own, queued before this one.
    scheduleMicrotask(() {
      final now = FocusManager.instance.primaryFocus;
      if (!mounted || (moved && now != from && _rowOf(now) != null)) return;
      _row = from;
      _bar.traversalDescendants.firstOrNull?.requestFocus();
    });
  }

  /// With a TV remote, Up and Left out of the bar go back to the row it was
  /// reached from. Rows laid out under the bar would answer otherwise.
  KeyEventResult _barKey(FocusNode bar, KeyEvent e) {
    final row = _row;
    if (e is KeyUpEvent ||
        context.input != InputMode.remote ||
        !(row?.context?.mounted ?? false)) {
      return KeyEventResult.ignored;
    }
    final out = switch (e.logicalKey) {
      LogicalKeyboardKey.arrowUp => true,
      LogicalKeyboardKey.arrowLeft =>
        bar.traversalDescendants.firstOrNull?.hasPrimaryFocus ?? false,
      _ => false,
    };
    if (!out) return KeyEventResult.ignored;
    row!.requestFocus();
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) => SelectionScope(
    controller: _controller,
    child: PopScope(
      canPop: !_active,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _controller.clear();
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: CallbackShortcuts(
              bindings: {
                if (_active) ...{
                  const SingleActivator(LogicalKeyboardKey.arrowRight): _right,
                  const SingleActivator(LogicalKeyboardKey.keyA, meta: true):
                      _all,
                  const SingleActivator(LogicalKeyboardKey.keyA, control: true):
                      _all,
                },
              },
              child: widget.child,
            ),
          ),
          if (_active)
            Focus(
              focusNode: _bar,
              onKeyEvent: _barKey,
              child: const FocusGroup(child: SelectionBar()),
            ),
        ],
      ),
    ),
  );

  void _all() {
    if (!_controller.all) _controller.toggleAll();
  }
}
