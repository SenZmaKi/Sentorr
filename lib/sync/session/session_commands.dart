import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:logging/logging.dart';

import '../../player/playback_controls.dart';
import '../../player/playback_speed.dart';
import '../../player/stream/stream_status.dart';
import '../../settings/file_delays.dart';
import '../../settings/playback_preferences.dart';
import '../commands/receiver.dart';
import 'commands.dart';
import 'session_host.dart';

final _log = Logger('sentorr.sync.session');

typedef _Handler = FutureOr<CommandReply> Function(
  ReceivedCommand command,
  PlaybackControls controls,
);

const _done = CommandReply.done();

/// Carries out every [SessionCommand] on what [host] shares, until the
/// returned function is called.
VoidCallback answerSessionCommands(CommandReceiver receiver, SessionHost host) {
  final handlers = _SessionCommands(host).all;
  final stops = [
    for (final MapEntry(key: name, value: handler) in handlers.entries)
      receiver.handle(name, (command) {
        final controls = host.controls;
        if (controls == null) {
          // Two devices closing it at once both got what they asked for.
          return name == SessionCommand.close
              ? _done
              : const CommandReply.refused('Nothing is playing there now.');
        }
        final refusal = _refusal(command, host);
        return refusal == null
            ? handler(command, controls)
            : CommandReply.refused(refusal);
      }),
  ];
  return () {
    for (final stop in stops) {
      stop();
    }
  };
}

/// Why [command] was not meant for what plays now; null when it was.
String? _refusal(ReceivedCommand command, SessionHost host) {
  const moved = 'Playback has moved to another device.';
  final current = host.current;
  if (current == null) return moved;
  if (command.arguments[SessionCommand.session] != current.id) {
    return 'Something else is playing there now.';
  }
  return command.epoch == current.epoch ? null : moved;
}

class _SessionCommands {
  _SessionCommands(this._host);
  final SessionHost _host;
  Duration? _retried;

  late final all = <String, _Handler>{
    SessionCommand.play: _play,
    SessionCommand.pause: (_, controls) => _accepted(controls.pause()),
    SessionCommand.seek: _seek,
    SessionCommand.speed: (command, controls) => _accepted(
      controls.setSpeed(
        _number(
          command,
          'speed',
        ).clamp(PlaybackSpeed.presets.first, PlaybackSpeed.presets.last),
      ),
    ),
    SessionCommand.volume: (command, controls) => _accepted(
      controls.setVolume(
        _number(command, 'volume').clamp(0, PlaybackPreferences.maxVolume),
      ),
    ),
    SessionCommand.mute: _mute,
    SessionCommand.audio: (command, controls) {
      final id = _text(command, 'id');
      if (!controls.tracks.value.audio.any((t) => t.id == id)) {
        return const CommandReply.refused('That sound is not available now.');
      }
      controls.chooseAudio(id);
      return _done;
    },
    SessionCommand.caption: (command, controls) {
      final id = _text(command, 'id');
      if (!controls.captions.value.tracks.any((t) => t.id == id)) {
        return const CommandReply.refused(
          'Those captions are not available now.',
        );
      }
      controls.chooseCaptions(id);
      return _done;
    },
    SessionCommand.captions: (command, controls) {
      controls.setCaptions(_flag(command, 'on'));
      return _done;
    },
    SessionCommand.audioDelay: (command, controls) {
      controls.setAudioDelay(_delay(command));
      return _done;
    },
    SessionCommand.captionDelay: (command, controls) {
      controls.setCaptionDelay(_delay(command));
      return _done;
    },
    SessionCommand.jump: _jump,
    SessionCommand.next: _next,
    SessionCommand.retry: _retry,
    SessionCommand.retryNext: (_, controls) {
      controls.retryNext();
      return _done;
    },
    SessionCommand.close: (_, controls) {
      // As closing it there does: it would be heard while it fades away.
      controls.local?.engine.silence().ignore();
      controls.close();
      return _done;
    },
  };

  FutureOr<CommandReply> _play(_, PlaybackControls controls) {
    // An app set to pause while it is out of sight may not start there.
    if (controls.local?.engine.intent.allowed() == false) {
      return const CommandReply.refused(
        'Open Sentorr on that device to play there.',
      );
    }
    // From the end it plays again, as its own button does.
    final restart = controls.completed.value ? _host.seek(Duration.zero) : null;
    return _accepted(
      restart == null
          ? controls.play()
          : Future.wait([restart, controls.play()]),
    );
  }

  FutureOr<CommandReply> _seek(
    ReceivedCommand command,
    PlaybackControls controls,
  ) {
    final asked = Duration(
      milliseconds: _number(command, 'positionMs').round(),
    );
    // The player would forget it while it opens a file.
    final stage = controls.status.value?.stage;
    if (stage != StreamStage.streaming && stage != StreamStage.reconnecting) {
      return const CommandReply.refused('That has not loaded yet.');
    }
    final end = controls.duration.value;
    return _accepted(
      _host.seek(
        asked < Duration.zero
            ? Duration.zero
            : end > Duration.zero && asked > end
            ? end
            : asked,
      ),
    );
  }

  Future<CommandReply> _mute(
    ReceivedCommand command,
    PlaybackControls controls,
  ) async {
    final volume = controls.volume.value;
    final level = _flag(command, 'muted') == (volume == 0)
        ? volume
        : await controls.toggleMute();
    return CommandReply.done({'volume': level});
  }

  FutureOr<CommandReply> _jump(
    ReceivedCommand command,
    PlaybackControls controls,
  ) {
    final id = _text(command, 'item');
    final queue = controls.session.value?.queue;
    // Another device got there first.
    if (queue?.current.id == id) return _done;
    final index = queue?.items.indexWhere((i) => i.id == id) ?? -1;
    if (index < 0) {
      return const CommandReply.refused('That is no longer in the queue.');
    }
    controls.jump(index);
    return _done;
  }

  FutureOr<CommandReply> _next(
    ReceivedCommand command,
    PlaybackControls controls,
  ) {
    final after = _text(command, 'after');
    final session = controls.session.value, queue = session?.queue;
    // Another device, or the end of the item, got there first.
    if (queue != null && queue.current.id != after) return _done;
    if (queue == null ||
        (queue.next == null && !queue.canExtend && !session!.resolving)) {
      return const CommandReply.refused('Nothing comes after this.');
    }
    controls.next();
    return _done;
  }

  /// Once for two devices asking together: the second would start over what
  /// the first began.
  FutureOr<CommandReply> _retry(_, PlaybackControls controls) {
    final now = _host.now, last = _retried;
    if (controls.status.value?.stage != StreamStage.failed ||
        (last != null && now - last < const Duration(seconds: 1))) {
      return _done;
    }
    _retried = now;
    controls.retry();
    return _done;
  }
}

/// Answers once the player took the command. One it is slow to finish, such
/// as a seek into what is not downloaded, shows in the session instead.
Future<CommandReply> _accepted(Future<Object?> command) async {
  await command.timeout(
    const Duration(milliseconds: 500),
    onTimeout: () {
      command.then<void>(
        (_) {},
        onError: (Object error) =>
            _log.info('A command failed after it was accepted: $error'),
      );
      return null;
    },
  );
  return _done;
}

double _number(ReceivedCommand command, String name) =>
    switch (command.arguments[name]) {
      final num value when value.isFinite => value.toDouble(),
      _ => throw FormatException('No $name'),
    };

String _text(ReceivedCommand command, String name) =>
    switch (command.arguments[name]) {
      final String value => value,
      _ => throw FormatException('No $name'),
    };

bool _flag(ReceivedCommand command, String name) =>
    switch (command.arguments[name]) {
      final bool value => value,
      _ => throw FormatException('No $name'),
    };

Duration _delay(ReceivedCommand command) {
  final limit = FileDelays.limit.inMilliseconds;
  return Duration(
    milliseconds: _number(command, 'ms').clamp(-limit, limit).round(),
  );
}
