import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../sync/commands/result.dart';

/// What the viewer just asked of another device, shown in place of what that
/// device says. It holds until the command is answered, and [settle] longer
/// once done: the player there takes a moment to follow, and what it said
/// before may still be on its way. Until then nothing it says is shown, even
/// if it agrees, since that could be from before an earlier press. A command
/// that was not done stops holding at once.
class Prediction<T extends Object> {
  Prediction(this._ended);

  /// Longer than the topic's interval, a slow round trip and the player.
  static const settle = Duration(milliseconds: 500);

  /// The device's own word counts again.
  final VoidCallback _ended;
  T? _value;
  Future<CommandResult>? _command;
  Timer? _settling;

  /// Null when nothing was asked, or it has been answered for.
  T? get value => _value;
  bool get holds => _value != null;

  /// Shows [value] for as long as [command] warrants, in place of any other.
  void hold(T value, Future<CommandResult> command) {
    forget();
    _value = value;
    _command = command;
    unawaited(
      command.then((result) {
        // A later press has taken over, and has its own answer coming.
        if (_command != command) return;
        if (result.isDone) {
          _settling = Timer(settle, _end);
        } else {
          _end();
        }
      }),
    );
  }

  /// The answer to [command] named the value it led to.
  void correct(T value, Future<CommandResult> command) {
    if (_command == command) _value = value;
  }

  void _end() {
    forget();
    _ended();
  }

  /// It no longer applies, e.g. to another item.
  void forget() {
    _settling?.cancel();
    _command = null;
    _value = null;
  }
}
