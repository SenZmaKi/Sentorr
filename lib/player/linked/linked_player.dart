import 'dart:async';

import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../shared/android_tv.dart';
import '../../shared/app_lifecycle.dart';
import '../../shared/errors/error_reports.dart';
import '../../sync/commands/sender.dart';
import '../../sync/devices.dart';
import '../../sync/link/link.dart';
import '../../sync/live/peer_topics.dart';
import '../../sync/session/device_info.dart';
import '../../sync/session/session_topic.dart';
import '../../sync/session/shared_session.dart';
import '../session.dart';
import 'linked_controls.dart';
import 'linked_playback.dart';

export 'linked_playback.dart';

final _log = Logger('sentorr.player.linked');

typedef _Heard = ({SharedSession? session, DeviceInfo? info});

/// What each linked device says it plays, by id. A device is missing until it
/// has said, and again once its link drops; one that plays nothing is not.
final _heardProvider = Provider<Map<String, _Heard>>((ref) {
  // As text, which compares by content.
  final ids = ref.watch(
    peerTopicsProvider.select(
      (devices) => [
        for (final MapEntry(:key, value: topics) in devices.entries)
          if (topics.containsKey(sessionTopic.name)) key,
      ].join('\n'),
    ),
  );
  return {
    for (final id in ids.split('\n'))
      if (id.isNotEmpty)
        id: (
          session: ref.watch(sessionTopic.from(id)),
          info: ref.watch(deviceInfoTopic.from(id)),
        ),
  };
});

/// The playback elsewhere that this device follows, whether or not something
/// plays here too. [linkedPlaybackProvider] is the one that shows.
final linkedPlayerProvider = NotifierProvider<LinkedPlayer, LinkedPlayback?>(
  LinkedPlayer.new,
);

/// Follows one session elsewhere at a time, until it ends or is put away.
class LinkedPlayer extends Notifier<LinkedPlayback?> {
  /// How long the last known session stays when its link drops: enough for a
  /// router's hiccup, not for a device that left.
  static const patience = Duration(seconds: 15);

  /// [patience] while the app is out of sight: a phone in a pocket loses its
  /// link more often, and nobody is shown that it did.
  static const patienceUnseen = Duration(minutes: 2);
  static const _tick = Duration(seconds: 1);

  Timer? _waiting;

  /// By session id, so the next one shows again.
  final _dismissed = <String>{};

  @override
  LinkedPlayback? build() {
    ref.onDispose(() => _waiting?.cancel());
    ref.listen(_heardProvider, (_, heard) => _follow(heard));
    return _choose(ref.read(_heardProvider));
  }

  /// Shows what [deviceId] plays in place of anything else elsewhere. False
  /// when it plays nothing. [handedOver] when it played here until now.
  bool open(String deviceId, {bool handedOver = false}) {
    final heard = ref.read(_heardProvider)[deviceId];
    final session = heard?.session;
    if (session == null) {
      _log.info('Nothing to control on $deviceId');
      return false;
    }
    _dismissed.remove(session.id);
    _show(_at(deviceId, heard!, asked: true, handedOver: handedOver));
    return true;
  }

  /// Puts the session away until another starts; or, when it was [asked] to
  /// end and does not, until that is known.
  void dismiss([Future<CommandResult>? asked]) {
    final was = state, id = was?.session.id;
    if (was == null || id == null) return;
    _dismissed.add(id);
    _show(_choose(ref.read(_heardProvider)));
    unawaited(
      asked?.then((result) {
        if (result.isDone || !ref.mounted) return;
        _log.info('Showing $id again: it was not ended');
        // Its page has gone, so the app says it.
        ErrorReports.report(
          'Couldn’t stop playback on ${was.device.name}',
          result.reason ?? 'It did not say why.',
        );
        _dismissed.remove(id);
        if (state == null) open(was.deviceId);
      }),
    );
  }

  void _show(LinkedPlayback? playback) {
    _waiting?.cancel();
    _waiting = null;
    state = playback;
  }

  void _follow(Map<String, _Heard> heard) {
    final now = state;
    if (now == null) return _show(_choose(heard));
    final id = _holder(now, heard);
    final there = heard[id];
    if (there?.session case final session?
        when !_dismissed.contains(session.id)) {
      return _show(_at(id, there!, asked: now.asked));
    }
    if (there != null) {
      _log.info('Playback ended on ${now.device.name}');
      return _show(_choose(heard));
    }
    if (_waiting != null) return;
    if (ref.read(devicesProvider).byId(id) == null) {
      _log.info('No longer showing ${now.device.name}: not paired');
      return _show(_choose(heard));
    }
    _log.info('${now.device.name} went out of reach while controlled');
    state = LinkedPlayback(
      deviceId: now.deviceId,
      device: now.device.outOfReach,
      session: now.session,
      asked: now.asked,
    );
    // Counted, since some phones freeze the app while locked: that time says
    // nothing about the other device.
    var waited = Duration.zero;
    _waiting = Timer.periodic(_tick, (_) {
      waited += _tick;
      if (waited < (_seen ? patience : patienceUnseen)) return;
      _log.info('${now.device.name} did not come back; no longer showing it');
      _show(_choose(ref.read(_heardProvider)));
    });
  }

  bool get _seen => switch (ref.read(AppLifecycleNotifier.provider)) {
    AppLifecycleState.resumed || AppLifecycleState.inactive => true,
    _ => false,
  };

  /// Who has the session shown: it may have moved, and of two that claim it
  /// the higher epoch does.
  String _holder(LinkedPlayback now, Map<String, _Heard> heard) {
    var id = now.deviceId, epoch = now.session.epoch;
    for (final MapEntry(:key, :value) in heard.entries) {
      final session = value.session;
      if (session?.id == now.session.id && session!.epoch > epoch) {
        id = key;
        epoch = session.epoch;
      }
    }
    return id;
  }

  /// What to show by itself: something under way, playing rather than paused.
  /// A television has no corner to spare for it.
  LinkedPlayback? _choose(Map<String, _Heard> heard) {
    if (isAndroidTv) return null;
    LinkedPlayback? paused;
    for (final MapEntry(:key, :value) in heard.entries) {
      final session = value.session;
      if (session == null ||
          _dismissed.contains(session.id) ||
          session.status == SessionStatus.ended ||
          session.status == SessionStatus.failed) {
        continue;
      }
      if (session.wanted) return _at(key, value);
      paused ??= _at(key, value);
    }
    return paused;
  }

  LinkedPlayback _at(
    String id,
    _Heard heard, {
    bool asked = false,
    bool handedOver = false,
  }) => LinkedPlayback(
    deviceId: id,
    device: LinkedDevice(
      name:
          heard.info?.name ??
          ref.read(devicesProvider).byId(id)?.name ??
          'another device',
      kind: heard.info?.kind ?? ref.read(devicesProvider).byId(id)?.kind,
    ),
    session: heard.session!,
    asked: asked,
    handedOver: handedOver,
  );
}

/// The playback elsewhere to show; null while something plays here, which
/// always comes first.
final linkedPlaybackProvider = Provider<LinkedPlayback?>(
  (ref) => ref.watch(playerSessionProvider.select((s) => s != null))
      ? null
      : ref.watch(linkedPlayerProvider),
);

/// Whether the app shows a player, for playback here or elsewhere.
final playerOpenProvider = Provider<bool>(
  (ref) =>
      ref.watch(playerSessionProvider.select((s) => s != null)) ||
      ref.watch(linkedPlaybackProvider.select((l) => l != null)),
);

/// Controls for [linkedPlaybackProvider], for as long as it is on one device.
final linkedControlsProvider = Provider.autoDispose<LinkedPlaybackControls?>((
  ref,
) {
  final id = ref.watch(linkedPlaybackProvider.select((l) => l?.deviceId));
  if (id == null) return null;
  final controls = LinkedPlaybackControls(
    ref.read(linkedPlaybackProvider)!,
    hub: ref.watch(linkHubProvider),
    sender: ref.watch(commandSenderProvider),
    hide: ref.read(linkedPlayerProvider.notifier).dismiss,
  );
  ref
    ..listen(linkedPlaybackProvider, (_, now) {
      if (now?.deviceId == id) controls.update(now!);
    })
    ..onDispose(controls.dispose);
  return controls;
});
