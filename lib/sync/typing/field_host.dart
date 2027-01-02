import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../shared/android_tv.dart';
import '../commands/receiver.dart';
import '../live/publisher.dart';
import 'shared_field.dart';

final _log = Logger('sentorr.sync.typing');

/// Whether typing here is a chore, so that other devices should offer to.
/// Asked each time: a TV may be recognised late.
final hardToTypeOnProvider = Provider<bool Function()>(
  (_) =>
      () => isAndroidTv,
);

/// Read before `linkLayerProvider`, so commands find their handlers.
final fieldHostProvider = Provider<FieldHost>((ref) {
  final host = FieldHost(
    ref.read(livePublisherProvider),
    ref.read(commandReceiverProvider),
  );
  ref.onDispose(host.dispose);
  return host;
});

/// A text field on this device, as [FieldHost] needs it.
abstract interface class TypingTarget {
  /// As it is now; its id is [FieldHost]'s to give.
  SharedField describe(String id);

  /// Puts [text] in it as if typed here.
  void type(String text);
  void submit();
}

/// Shares the text field with focus and fills in what other devices type.
class FieldHost {
  FieldHost(LivePublisher publisher, CommandReceiver receiver)
    : _publication = publisher.publish(sharedFieldTopic) {
    _stops = [
      receiver.handle(FieldCommand.type, (command) => _fill(command)),
      receiver.handle(
        FieldCommand.submit,
        (command) => _fill(command, submit: true),
      ),
    ];
  }

  final LivePublication<SharedField> _publication;
  late final List<VoidCallback> _stops;
  TypingTarget? _target;
  String _id = '';

  /// Shares [target] in place of any other.
  void focused(TypingTarget target) {
    if (_target == target) return;
    _target = target;
    _id = _newId();
    changed(target);
  }

  void changed(TypingTarget target) {
    if (_target == target) _publication.update(target.describe(_id));
  }

  void left(TypingTarget target) {
    if (_target != target) return;
    _target = null;
    _publication.update(null);
  }

  CommandReply _fill(ReceivedCommand command, {bool submit = false}) {
    final target = _target, text = command.arguments['text'];
    if (target == null || command.arguments['id'] != _id) {
      return const CommandReply.refused('That field is no longer open.');
    }
    if (text is! String) return const CommandReply.refused('No text came.');
    target.type(text);
    if (submit) {
      _log.info('Text submitted from ${command.deviceId}');
      target.submit();
    }
    return const CommandReply.done();
  }

  static final _random = Random.secure();
  static String _newId() =>
      [for (var i = 0; i < 4; i++) _random.nextInt(1 << 32).toRadixString(16)]
          .join('-');

  void dispose() {
    for (final stop in _stops) {
      stop();
    }
    _publication.close();
  }
}
