import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/imdb/models.dart';
import 'package:sentorr/notifications/notification_service.dart';
import 'package:sentorr/player/engine.dart';
import 'package:sentorr/player/linked/linked_player.dart'
    show LinkedPlayer, linkedPlayerProvider;
import 'package:sentorr/player/media_session/artwork.dart';
import 'package:sentorr/player/media_session/media_controls.dart';
import 'package:sentorr/player/media_session/media_session.dart';
import 'package:sentorr/player/media_session/permission.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/player/playback_controls.dart';
import 'package:sentorr/player/queue_builder.dart';
import 'package:sentorr/player/session.dart';
import 'package:sentorr/shared/android_tv.dart';
import 'package:sentorr/shared/persistence/json_file_store.dart';
import 'package:sentorr/sync/commands/receiver.dart';
import 'package:sentorr/sync/models.dart';
import 'package:sentorr/sync/session/shared_session.dart';

import '../../support/fake_sync.dart';
import '../../support/linked_devices.dart';
import '../../support/linked_tv.dart';
import '../../support/local_fake_controls.dart';
import '../../support/recording_media_session.dart';

const _image = ImdbImage(url: 'https://images.test/poster.jpg');

List<PlaybackItem> _episodes() => [
  for (var i = 1; i <= 3; i++)
    PlaybackItem(
      title: ImdbTitle(id: 'tt10$i', title: 'Episode $i'),
      series: ImdbTitle(id: 'tt1', title: 'Show', poster: _image),
      season: 1,
      episode: i,
    ),
];

class _Session extends PlayerSessionNotifier {
  void open(PlayerSession session) => state = session;
  @override
  void close() => state = null;
}

class _Prompt implements ControlsPrompt {
  final heard = <(AppLifecycleState, bool)>[];
  @override
  Future<void> lifecycleChanged(
    AppLifecycleState state, {
    required bool showing,
  }) async => heard.add((state, showing));
}

/// A phone's player, whose page is what makes and drops its controls.
class _Player extends LocalFakeControls {
  _Player(this._phone, super.session);

  final LinkedDevice _phone;

  _Session get _session =>
      _phone.container.read(playerSessionProvider.notifier) as _Session;
  void open() {
    _session.open(session.value!);
    _phone.container.read(openLocalControlsProvider).value = this;
  }

  @override
  void close() {
    super.close();
    _session.close();
    _phone.container.read(openLocalControlsProvider).value = null;
  }
}

/// The lock screen of a phone, for playback on it and on a TV.
void main() {
  late RecordingMediaSession system;
  late int fetched;

  void testControls(
    String name,
    Future<void> Function(LinkedDevices d, LinkedTv tv) run,
  ) => testLinked(
    name,
    (d) async {
      system = RecordingMediaSession();
      fetched = 0;
      addTearDown(() => isAndroidTv = false);
      d.connect();
      final tv = LinkedTv(d.tv.container, _episodes());
      d.phone.container.read(mediaControlsProvider).start();
      await d.pass(settle);
      await run(d, tv);
      await _become(d, AppLifecycleState.resumed);
    },
    onPhone: [
      ...syncOverrides(
        devices: [
          PairedDevice(
            id: 'tv',
            name: 'TV',
            certificatePem: '',
            pairedAt: DateTime(2026),
          ),
        ],
      ),
      mediaSessionProvider.overrideWith((_) => system),
      controlsPromptProvider.overrideWith((_) => _Prompt()),
      artworkBytesProvider.overrideWith(
        (_) => (url) async {
          fetched++;
          return Uint8List.fromList([1]);
        },
      ),
      playerSessionProvider.overrideWith(_Session.new),
      playbackEngineProvider.overrideWith(
        (_) => throw StateError('the lock screen asked for a player'),
      ),
    ],
  );

  _Player player(LinkedDevices d, {int index = 0}) {
    final items = _episodes();
    return _Player(
      d.phone,
      PlayerSession(
        request: PlayTitle(items.first.series!),
        queue: PlayQueue(items: items, index: index, kind: QueueKind.episodes),
      ),
    );
  }

  /// Longer than what was asked of the TV holds here.
  const answered = Duration(seconds: 1);

  testControls('a minute of playing here takes one update', (d, _) async {
    final here = player(d)..open();
    // The artwork follows.
    await d.pass(answered);
    final before = system.updates.length;
    expect(system.shown.title, 'Episode 1');
    expect(system.shown.subtitle, 'Show · S1 E1');
    expect(system.shown.status, MediaSessionStatus.playing);
    expect(system.shown.duration, const Duration(minutes: 40));
    expect(system.shown.hasNext, isTrue);
    expect(system.shown.hasPrevious, isFalse);
    expect(system.shown.device, isNull);
    expect(system.shown.artwork, isNotNull);

    for (var i = 0; i < 240; i++) {
      here.position.value += const Duration(milliseconds: 250);
      await d.pass(const Duration(milliseconds: 250));
    }
    expect(system.updates, hasLength(before));

    here.position.value += const Duration(minutes: 5);
    await d.pass(settle);
    expect(system.updates, hasLength(before + 1));
    expect(system.shown.position, const Duration(minutes: 16));
    here.buffering.value = true;
    await d.pass(answered);
    expect(system.shown.status, MediaSessionStatus.buffering);
    here.buffering.value = false;
    await d.pass(answered);
    here.speed.value = 1.5;
    await d.pass(answered);
    expect(system.shown.speed, 1.5);
    here.volume.value = 50;
    await d.pass(answered);
    expect(system.updates, hasLength(before + 4));
    expect(fetched, 1);
  });

  testControls('presses act on the player here', (d, _) async {
    final here = player(d)..open();
    await d.pass(settle);
    for (final action in const [
      MediaSessionPause(),
      MediaSessionPlay(),
      MediaSessionSeek(Duration(minutes: 20)),
      MediaSessionNext(),
      MediaSessionPrevious(),
      // The phone's own volume is Android's.
      MediaSessionVolume(10),
    ]) {
      system.press(action);
      await d.pass(settle);
    }
    expect(here.commands, ['pause', 'play', 'seek 1200', 'next', 'seek 0']);

    here
      ..completed.value = true
      ..commands.clear();
    system.press(const MediaSessionPlay());
    await d.pass(settle);
    expect(here.commands, ['seek 0', 'play']);

    here.commands.clear();
    system.press(const MediaSessionStop());
    await d.pass(answered + settle);
    // It would be heard until the app next draws.
    expect(here.commands, ['pause', 'close']);
    expect(system.active, isFalse);
  });

  testControls('swiping the app away stops only what plays here', (
    d,
    tv,
  ) async {
    final here = player(d)..open();
    await d.pass(settle);
    await _become(d, AppLifecycleState.paused);
    system.press(const MediaSessionDismissed());
    await d.pass(settle);
    expect(here.commands, ['pause']);
    expect(system.active, isFalse);

    await _become(d, AppLifecycleState.resumed);
    here.close();
    tv.says();
    await d.pass(settle);
    expect(system.active, isTrue);
    await _become(d, AppLifecycleState.paused);
    system.press(const MediaSessionDismissed());
    tv.says(status: SessionStatus.paused);
    await d.pass(answered);
    expect(tv.asked, isEmpty);
    expect(system.active, isFalse);
    await _become(d, AppLifecycleState.resumed);
    expect(system.active, isTrue);
  });

  testControls('a TV shows by name, and only news is sent', (d, tv) async {
    tv.says(volume: 60);
    await d.pass(answered);
    expect(system.shown.title, 'Episode 1');
    expect(system.shown.device!.name, 'Living room TV');
    expect(system.shown.device!.volume, 60);
    expect(system.shown.device!.maxVolume, 100);
    final before = system.updates.length;
    await d.pass(const Duration(minutes: 1));
    expect(system.updates, hasLength(before));

    // With the phone locked, too.
    await _become(d, AppLifecycleState.paused);
    tv.says(position: const Duration(minutes: 30), at: d.tv.hub.now);
    await d.pass(answered);
    expect(system.updates, hasLength(before + 1));
    expect(system.shown.position.inMinutes, 30);
    tv.says(index: 1, status: SessionStatus.paused);
    await d.pass(answered);
    expect(system.shown.title, 'Episode 2');
    expect(system.shown.status, MediaSessionStatus.paused);
    expect(system.clears, 0);
  });

  testControls('presses reach the TV from a locked phone', (d, tv) async {
    tv.says(index: 1);
    await d.pass(settle);
    await _become(d, AppLifecycleState.paused);
    for (final action in const [
      MediaSessionPause(),
      MediaSessionPlay(),
      MediaSessionSeek(Duration(minutes: 20)),
      MediaSessionNext(),
      MediaSessionStop(),
    ]) {
      system.press(action);
      await d.pass(settle);
    }
    expect(tv.asked, ['pause', 'play', 'seek', 'next', 'close']);
    expect(tv.received[2].arguments['positionMs'], 1200000);
    await d.pass(answered);
    expect(system.active, isFalse);
  });

  testControls('a refused press puts the lock screen right', (d, tv) async {
    tv.says();
    await d.pass(settle);
    tv.answer = (_) => const CommandReply.refused('Not now.');
    final before = system.updates.length;
    system.press(const MediaSessionPause());
    await d.pass(answered);
    expect(system.updates.length, greaterThan(before));
    expect(system.shown.status, MediaSessionStatus.playing);
  });

  testControls('volume buttons stop at the TV’s normal level', (d, tv) async {
    tv.says(volume: 95);
    await d.pass(settle);
    system.press(const MediaSessionVolume(130));
    await d.pass(settle);
    expect(tv.received.last.arguments['volume'], 100);
    expect(system.shown.device!.volume, 100);
    // It settled lower.
    tv.says(volume: 90);
    await d.pass(answered);
    expect(system.shown.device!.volume, 90);

    // Turned up in the app: they go back to it, not past it.
    tv.says(volume: 150);
    await d.pass(answered);
    expect(system.shown.device!.maxVolume, 150);
    system.press(const MediaSessionVolume(145));
    tv.says(volume: 145);
    await d.pass(answered);
    expect(system.shown.device!.maxVolume, 150);
    system.press(const MediaSessionVolume(155));
    await d.pass(settle);
    expect(tv.received.last.arguments['volume'], 150);
    tv.says(volume: 80);
    await d.pass(answered);
    expect(system.shown.device!.maxVolume, 100);
  });

  testControls('playback moves there and back without a flicker', (
    d,
    tv,
  ) async {
    final here = player(d)..open();
    await d.pass(settle);
    expect(system.shown.device, isNull);
    // The TV has not said so yet.
    here.close();
    await d.pass(settle);
    tv.says();
    await d.pass(settle);
    expect(system.shown.device?.name, 'Living room TV');

    // The session is there before the page that plays it.
    final back = player(d);
    back._session.open(back.session.value!);
    await d.pass(settle);
    tv.close();
    back.open();
    await d.pass(settle);
    expect(system.shown.device, isNull);
    await d.pass(answered);
    expect(system.clears, 0);

    back.close();
    await d.pass(MediaControls.gap + settle);
    expect(system.clears, 1);
  });

  testControls('hiding it, or losing the TV for good, ends it', (d, tv) async {
    tv.says();
    await d.pass(settle);
    await d.phone.hub.links['tv']!.close();
    await d.pass(const Duration(seconds: 5));
    expect(system.shown.subtitle, 'Out of reach');
    expect(system.active, isTrue);
    await d.pass(LinkedPlayer.patience);
    expect(system.active, isFalse);

    d.connect();
    await d.pass(settle);
    expect(system.active, isTrue);
    d.phone.container.read(linkedPlayerProvider.notifier).dismiss();
    await d.pass(answered + settle);
    expect(system.active, isFalse);
    expect(tv.asked, isEmpty);
  });

  testControls('a locked phone keeps its controls without a link, and a press '
      'waits for the next one', (d, tv) async {
    tv.says();
    await d.pass(settle);
    await _become(d, AppLifecycleState.paused);
    await d.phone.hub.links['tv']!.close();
    await d.pass(LinkedPlayer.patience * 2);
    expect(system.active, isTrue);

    system.press(const MediaSessionPause());
    await d.pass(const Duration(seconds: 3));
    expect(tv.asked, isEmpty);
    expect(system.shown.status, MediaSessionStatus.paused);
    d.connect();
    await d.pass(settle);
    expect(tv.asked, ['pause']);

    await d.phone.hub.links['tv']!.close();
    await d.pass(LinkedPlayer.patienceUnseen + MediaControls.gap + settle);
    expect(system.active, isFalse);
  });

  testControls('it starts only in sight, and rests after a long pause', (
    d,
    tv,
  ) async {
    await _become(d, AppLifecycleState.paused);
    tv.says();
    await d.pass(answered);
    expect(system.updates, isEmpty);
    await _become(d, AppLifecycleState.resumed);
    expect(system.active, isTrue);

    await _become(d, AppLifecycleState.paused);
    tv.says(status: SessionStatus.paused);
    await d.pass(MediaControls.pauseLimit - const Duration(minutes: 1));
    expect(system.active, isTrue);
    await d.pass(const Duration(minutes: 2));
    expect(system.active, isFalse);
    await _become(d, AppLifecycleState.resumed);
    expect(system.active, isTrue);
  });

  testControls('a player restored at launch waits to be played', (d, _) async {
    final here = player(d)
      ..playing.value = false
      ..open();
    await d.pass(answered);
    expect(system.updates, isEmpty);
    here.playing.value = true;
    await d.pass(settle);
    expect(system.active, isTrue);
  });

  testControls('Play on the lock screen outlasts the app’s own pause', (
    d,
    _,
  ) async {
    final here = player(d)..open();
    await d.pass(settle);
    system.press(const MediaSessionPlay());
    await d.pass(settle);
    expect(here.engine.intent.outside, isFalse);
    await _become(d, AppLifecycleState.paused);
    here.playing.value = false;
    system.press(const MediaSessionPlay());
    await d.pass(settle);
    expect(here.engine.intent.outside, isTrue);
  });

  testControls('a television shows none', (d, _) async {
    isAndroidTv = true;
    player(d).open();
    await d.pass(answered);
    expect(system.updates, isEmpty);
  });

  test('notifications are asked for once, on coming back', () async {
    final store = _MemoryStore();
    Future<int> leaveAndReturn({required bool showing}) async {
      final notifications = _Notifications();
      final prompt = ControlsPrompt(store, notifications);
      for (var i = 0; i < 2; i++) {
        for (final state in [
          AppLifecycleState.paused,
          AppLifecycleState.resumed,
        ]) {
          await prompt.lifecycleChanged(state, showing: showing);
        }
      }
      return notifications.asked;
    }

    expect(await leaveAndReturn(showing: false), 0);
    expect(await leaveAndReturn(showing: true), 1);
    expect(await leaveAndReturn(showing: true), 0);
  });
}

Future<void> _become(LinkedDevices d, AppLifecycleState state) async {
  final binding = WidgetsBinding.instance;
  final out = [
    AppLifecycleState.resumed,
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
  ];
  var at = out.indexOf(binding.lifecycleState ?? AppLifecycleState.resumed);
  final to = out.indexOf(state);
  while (at != to) {
    at += at < to ? 1 : -1;
    binding.handleAppLifecycleStateChanged(out[at]);
  }
  await d.pass(settle);
}

class _MemoryStore implements JsonFileStore {
  Map<String, dynamic>? _value;
  @override
  Future<Map<String, dynamic>?> read() async => _value;
  @override
  Future<void> write(Map<String, dynamic> value) async => _value = value;
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Notifications implements NotificationService {
  int asked = 0;
  @override
  Future<bool?> systemPermission() async => false;
  @override
  Future<bool> requestPermission() async {
    asked++;
    return false;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
