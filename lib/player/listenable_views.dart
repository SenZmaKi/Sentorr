import 'dart:async';

import 'package:flutter/foundation.dart';

/// Reads a value from where it lives, and tells of changes there.
class ListenableView<T> implements ValueListenable<T> {
  const ListenableView(this._changes, this._read);

  final Listenable _changes;
  final T Function() _read;

  @override
  T get value => _read();
  @override
  void addListener(VoidCallback listener) => _changes.addListener(listener);
  @override
  void removeListener(VoidCallback listener) =>
      _changes.removeListener(listener);
}

class Changes extends ChangeNotifier {
  void notify() => notifyListeners();
}

/// Works only while someone listens, so there is nothing to dispose.
abstract class WhileListened extends ChangeNotifier {
  @protected
  void started();
  @protected
  void stopped();

  @override
  void addListener(VoidCallback listener) {
    final first = !hasListeners;
    super.addListener(listener);
    if (first) started();
  }

  @override
  void removeListener(VoidCallback listener) {
    final listened = hasListeners;
    super.removeListener(listener);
    if (listened && !hasListeners) stopped();
  }
}

/// Tells of each event of [_stream].
class StreamChanges extends WhileListened {
  StreamChanges(this._stream);

  final Stream<Object?> _stream;
  StreamSubscription<Object?>? _events;

  @override
  void started() => _events = _stream.listen((_) => notifyListeners());

  @override
  void stopped() {
    unawaited(_events?.cancel());
    _events = null;
  }
}
