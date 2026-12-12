import 'package:dio/dio.dart';

/// Forwards [parent]'s cancellation to the attached request until detached.
/// A future's listener cannot be removed, so a link holds one request at a
/// time and lets go of it once detached: a long-lived [parent] keeps only
/// an empty link per operation, never its requests.
CancelLink linkCancel(CancelToken? parent, [CancelToken? child]) {
  final link = CancelLink._(child);
  parent?.whenCancel.then((error) => link._child?.cancel(error));
  return link;
}

class CancelLink {
  CancelLink._(this._child);
  CancelToken? _child;

  /// Forwards to [child] instead of any earlier request.
  void attach(CancelToken child) => _child = child;
  void detach() => _child = null;
}
