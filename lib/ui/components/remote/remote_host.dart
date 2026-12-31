import 'package:flutter/widgets.dart';

import '../../shared/layout/adaptive.dart';
import 'remote_controller.dart';

/// Makes the app beneath it work from a sofa when its input is a TV remote:
/// text sized for the distance, and directional focus that follows the
/// app's rows, grids and pages. Goes once, inside `MaterialApp.builder`
/// under the [AdaptiveScope], so every route shares it.
class RemoteHost extends StatefulWidget {
  const RemoteHost({super.key, required this.child});

  final Widget child;

  @override
  State<RemoteHost> createState() => _RemoteHostState();
}

class _RemoteHostState extends State<RemoteHost> {
  RemoteController? _controller;
  late final _policy = _RemotePolicy(this);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final remote = context.input == InputMode.remote;
    if (remote == (_controller != null)) return;
    _controller?.dispose();
    _controller = remote ? RemoteController() : null;
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (controller == null) return widget.child;
    final media = MediaQuery.of(context);
    return MediaQuery(
      data: media.copyWith(textScaler: TenFootTextScaler(media.textScaler)),
      child: RemoteScope(
        controller: controller,
        child: FocusTraversalGroup(policy: _policy, child: widget.child),
      ),
    );
  }
}

class _RemotePolicy extends FocusTraversalPolicy {
  _RemotePolicy(this._host);

  final _RemoteHostState _host;
  final _reading = ReadingOrderTraversalPolicy();

  @override
  FocusNode? findFirstFocusInDirection(
    FocusNode currentNode,
    TraversalDirection direction,
  ) => _reading.findFirstFocusInDirection(currentNode, direction);

  @override
  Iterable<FocusNode> sortDescendants(
    Iterable<FocusNode> descendants,
    FocusNode currentNode,
  ) => _reading.sortDescendants(descendants, currentNode);

  @override
  bool inDirection(FocusNode currentNode, TraversalDirection direction) =>
      _host._controller?.move(currentNode, direction) ?? false;
}
