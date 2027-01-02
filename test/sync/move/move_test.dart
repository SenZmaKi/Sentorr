import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/player/linked/linked_player.dart';
import 'package:sentorr/player/queue_builder.dart';
import 'package:sentorr/player/session.dart';
import 'package:sentorr/shared/errors/error_reports.dart';
import 'package:sentorr/sync/commands/sender.dart';
import 'package:sentorr/sync/link/link.dart';
import 'package:sentorr/sync/move/commands.dart';
import 'package:sentorr/sync/move/notifier.dart';
import 'package:sentorr/sync/places.dart';

import '../../support/moving_devices.dart';

const _half = Duration(milliseconds: 500);

extension on MovingDevices {
  MovingDevice get phone => this['phone'];
  MovingDevice get tv => this['tv'];
}

extension on MovingDevice {
  MoveNotifier get move => container.read(moveProvider.notifier);
  PlaceState get place => container.read(moveProvider);
  LinkedPlayback? get remote => container.read(linkedPlaybackProvider);

  PlaybackPlace to(String id) =>
      container.read(playbackPlacesProvider).firstWhere((p) => p.id == id);

  MoveFrom get playing => MoveFrom(id, host.current!);

  Future<CommandResult> ask(
    String device,
    String name,
    MoveFrom from, [
    Map<String, dynamic> arguments = const {},
  ]) => container
      .read(commandSenderProvider)
      .send(
        device,
        name,
        arguments: {...from.toJson(), ...arguments},
        epoch: from.session.epoch,
        expires: const Duration(seconds: 4),
      );
}

bool Function(LinkMessage) _drops(String command) =>
    (m) => m is CommandMessage && m.name == command;

void main() {
  // What failed on purpose would otherwise wait for another file's toasts.
  tearDown(() async {
    final reports = ErrorReports.stream.listen((_) {});
    await pumpEventQueue();
    await reports.cancel();
  });

  testMove('a film goes to the TV in one tap, and the phone shows it there', (
    devices,
  ) async {
    final MovingDevices(:phone, :tv) = devices;
    final id = phone.host.current!.id, queue = phone.session!.queue!;
    tv.prepare = (e) => e.seekTime = const Duration(milliseconds: 300);
    phone.move.opened();
    await devices.pass(const Duration(seconds: 3));
    // Prepared, unseen and unheard, while the phone plays on.
    expect(tv.engines, hasLength(1));
    expect(tv.sounds, isFalse);
    expect(tv.session, isNull);
    expect(phone.plays, isTrue);

    final place = phone.to('tv');
    unawaited(phone.move.choose(place));
    phone.move.closed(place);
    expect(phone.place.preparing, 'tv');
    await devices.pass(const Duration(seconds: 2));
    expect(tv.plays, isTrue);
    expect(tv.engines, hasLength(1));
    expect(tv.host.current, (id: id, epoch: 2));
    expect(tv.session!.queue!.items.map((i) => i.id), [
      for (final i in queue.items) i.id,
    ]);
    expect(tv.session!.queue!.index, queue.index);
    // Only the seek that placed the picture: it starts where it is held.
    expect(tv.engine!.native.seeks, hasLength(1));
    expect(phone.session, isNull);
    expect(phone.engine, isNull);
    expect(phone.remote!.deviceId, 'tv');
    expect(phone.place.current, 'tv');
    expect(phone.place.preparing, isNull);
    expect(devices.clashed, isFalse);
  });

  testMove('a paused film is still paused on the TV, until Play', (
    devices,
  ) async {
    final MovingDevices(:phone, :tv) = devices;
    await phone.engine!.intent.pause();
    final at = phone.position;
    unawaited(phone.move.choose(phone.to('tv')));
    await devices.pass(const Duration(seconds: 8));
    expect(tv.session, isNotNull);
    expect(tv.plays, isFalse);
    expect(tv.sounds, isFalse);
    expect(tv.position, at);
    expect(phone.session, isNull);
    expect(phone.remote!.deviceId, 'tv');
    unawaited(phone.container.read(linkedControlsProvider)!.play());
    await devices.pass(const Duration(seconds: 1));
    expect(tv.plays, isTrue);
    expect(devices.clashed, isFalse);
  });

  testMove('and it comes back, with the phone showing it all along', (
    devices,
  ) async {
    final MovingDevices(:phone, :tv) = devices;
    // The lock screen's controls go when nothing plays for a second.
    var gone = 0;
    void look() {
      if (!phone.container.read(playerOpenProvider)) gone++;
    }

    phone.container
      ..listen(playerSessionProvider, (_, _) => look())
      ..listen(linkedPlayerProvider, (_, _) => look());
    unawaited(phone.move.choose(phone.to('tv')));
    await devices.pass(const Duration(seconds: 3));
    final at = tv.position;
    unawaited(phone.move.choose(phone.to('phone')));
    await devices.pass(const Duration(seconds: 3));
    expect(phone.plays, isTrue);
    expect(gone, 0);
    expect(phone.host.current!.epoch, 3);
    expect(phone.position - at, lessThan(const Duration(seconds: 4)));
    expect(tv.session, isNull);
    expect(devices.clashed, isFalse);
  });

  testMove(
    'a third device moves it between two others',
    names: const ['phone', 'tv', 'laptop'],
    (devices) async {
      final laptop = devices['laptop'];
      laptop.container.read(linkedPlayerProvider.notifier).open('phone');
      await devices.pass();
      unawaited(laptop.move.choose(laptop.to('tv')));
      await devices.pass(const Duration(seconds: 3));
      expect(devices.tv.plays, isTrue);
      expect(devices.phone.session, isNull);
      expect(laptop.remote!.deviceId, 'tv');
      expect(devices.clashed, isFalse);
    },
  );

  testMove('one that cannot open there leaves playback alone', (devices) async {
    final MovingDevices(:phone, :tv) = devices;
    final reports = <ErrorReport>[];
    final sub = ErrorReports.stream.listen(reports.add);
    tv.prepare = (e) => e.native.failOpen = true;
    phone.move.opened();
    await devices.pass(_half);
    expect(phone.place.failure!.placeId, 'tv');
    expect(phone.place.failure!.reason, isNotEmpty);
    unawaited(phone.move.choose(phone.to('tv')));
    final before = phone.position;
    await devices.pass(const Duration(seconds: 2));
    expect(phone.place.failure!.placeId, 'tv');
    expect(phone.place.preparing, isNull);
    expect(reports.last.title, "Couldn't play on tv");
    expect(phone.plays, isTrue);
    // It never stopped for it.
    expect(phone.position - before, const Duration(seconds: 2));
    expect(tv.session, isNull);
    unawaited(sub.cancel());
  });

  testMove('a lost answer is asked for again, and stops it once', (
    devices,
  ) async {
    final MovingDevices(:phone, :tv) = devices;
    var lost = 0;
    (phone.hub.links['tv']! as dynamic).drop = (LinkMessage m) =>
        m is ResultMessage && m.data.containsKey('epoch') && lost++ == 0;
    unawaited(phone.move.choose(phone.to('tv')));
    await devices.pass(const Duration(seconds: 5));
    expect(lost, greaterThan(1));
    expect(tv.plays, isTrue);
    expect(tv.host.current!.epoch, 2);
    expect(devices.clashed, isFalse);
  });

  testMove('an answer later than three seconds starts nothing', (
    devices,
  ) async {
    final MovingDevices(:phone, :tv) = devices;
    (phone.hub.links['tv']! as dynamic).drop = (LinkMessage m) =>
        m is ResultMessage && m.data.containsKey('epoch');
    unawaited(phone.move.choose(phone.to('tv')));
    await devices.pass(const Duration(seconds: 2));
    expect(phone.plays, isFalse);
    await devices.pass(const Duration(seconds: 6));
    expect(tv.session, isNull);
    expect(tv.sounds, isFalse);
    expect(phone.plays, isTrue);
    expect(phone.place.failure!.placeId, 'tv');
    // Over one that starts late after all.
    expect(phone.host.current!.epoch, 3);
    expect(devices.clashed, isFalse);
  });

  testMove('one that does not start in time gives it back', (devices) async {
    final MovingDevices(:phone, :tv) = devices;
    phone.move.opened();
    await devices.pass(_half);
    unawaited(phone.move.choose(phone.to('tv')));
    // It stalls once it has taken over.
    tv.engines.single.native.stalls = true;
    await devices.pass(const Duration(seconds: 2));
    expect(phone.plays, isFalse);
    await devices.pass(const Duration(seconds: 3));
    expect(tv.session, isNull);
    expect(phone.plays, isTrue);
    expect(phone.place.failure!.reason, contains('too long'));
    expect(devices.clashed, isFalse);
  });

  testMove('with nothing heard for five seconds it plays on', (devices) async {
    final MovingDevices(:phone, :tv) = devices;
    final result = await tv
        .ask('phone', MoveCommand.commit, phone.playing, {
          'item': phone.session!.current!.id,
          'atMs': 0,
        })
        .timeoutAfter(devices);
    expect(result.isDone, isTrue);
    await devices.pass(const Duration(milliseconds: 4500));
    expect(phone.plays, isFalse);
    await devices.pass(const Duration(seconds: 1));
    expect(phone.plays, isTrue);
    expect(phone.host.current!.epoch, 3);
  });

  testMove('one that opens there and is gone before it plays is not waited '
      'for', (devices) async {
    final MovingDevices(:phone, :tv) = devices;
    final key = phone.playing;
    await tv
        .ask('phone', MoveCommand.commit, key, {
          'item': phone.session!.current!.id,
          'atMs': 0,
        })
        .timeoutAfter(devices);
    final request = requestFor(phone.session!.current!);
    tv.host.openAs(request, id: key.session.id, epoch: 2);
    tv.prepare = (engine) => engine.native.stalls = true;
    tv.play(request: request);
    await devices.pass(const Duration(seconds: 2));
    expect(tv.host.current!.epoch, 2);
    expect(phone.plays, isFalse);
    tv.container.read(playerSessionProvider.notifier).close();
    await devices.pass(const Duration(seconds: 4));
    expect(phone.plays, isTrue);
  });

  testMove(
    'a link lost after it stopped leaves it paused, for Play to resume',
    (devices) async {
      final MovingDevices(:phone, :tv) = devices;
      final reports = <ErrorReport>[];
      final sub = ErrorReports.stream.listen(reports.add);
      // The TV takes over, but the phone never hears that it plays.
      final link = phone.hub.links['tv']!;
      (tv.hub.links['phone']! as dynamic).drop = (LinkMessage m) =>
          m is LiveMessage;
      unawaited(phone.move.choose(phone.to('tv')));
      while (!tv.plays) {
        await devices.pass(const Duration(milliseconds: 10));
      }
      unawaited(link.close());
      await devices.pass(const Duration(seconds: 10));
      expect(phone.plays, isFalse);
      expect(phone.session, isNotNull);
      expect(tv.plays, isTrue);
      expect(reports.last.message, contains('Press Play'));

      // Pressed, it has the session: the TV stops as soon as it hears.
      unawaited(phone.host.controls!.play());
      await devices.pass(_half);
      expect(phone.plays, isTrue);
      devices.connect('phone', 'tv');
      await devices.pass(_half);
      expect(tv.plays, isFalse);
      expect(phone.plays, isTrue);
      unawaited(sub.cancel());
    },
  );

  testMove('untouched, it follows the TV once the link is back', (
    devices,
  ) async {
    final MovingDevices(:phone, :tv) = devices;
    (tv.hub.links['phone']! as dynamic).drop = (LinkMessage m) =>
        m is LiveMessage;
    unawaited(phone.move.choose(phone.to('tv')));
    await devices.pass(const Duration(seconds: 3));
    expect(tv.plays, isTrue);
    unawaited(phone.hub.links['tv']!.close());
    await devices.pass(const Duration(seconds: 3));
    devices.connect('phone', 'tv');
    await devices.pass(_half);
    expect(phone.session, isNull);
    expect(phone.remote!.deviceId, 'tv');
    expect(devices.clashed, isFalse);
  });

  for (final (after, resumes) in [(10, true), (40, false)]) {
    testMove('the TV never got it: ${after}s later the phone '
        '${resumes ? 'plays on' : 'stays paused'} once the link is back', (
      devices,
    ) async {
      final MovingDevices(:phone, :tv) = devices;
      // The phone stops, but the TV never hears that it did.
      (phone.hub.links['tv']! as dynamic).drop = (LinkMessage m) =>
          m is ResultMessage && m.data.containsKey('epoch');
      unawaited(phone.move.choose(phone.to('tv')));
      while (phone.plays) {
        await devices.pass(const Duration(milliseconds: 10));
      }
      unawaited(phone.hub.links['tv']!.close());
      await devices.pass(Duration(seconds: after));
      expect(phone.plays, isFalse);
      expect(tv.session, isNull);
      devices.connect('phone', 'tv');
      await devices.pass(const Duration(seconds: 6));
      expect(phone.plays, resumes);
      expect(tv.sounds, isFalse);
      expect(devices.clashed, isFalse);
    });
  }

  testMove(
    'two at once: one gets it, and it plays in one place',
    names: const ['phone', 'tv', 'laptop'],
    (devices) async {
      final MovingDevices(:phone, :tv) = devices;
      final laptop = devices['laptop'], from = phone.playing;
      unawaited(tv.ask('laptop', MoveCommand.here, from));
      unawaited(laptop.ask('tv', MoveCommand.here, from));
      await devices.pass(const Duration(seconds: 4));
      expect([tv, laptop].where((d) => d.plays), hasLength(1));
      expect(phone.session, isNull);
      expect(devices.clashed, isFalse);
    },
  );

  testMove('of two that claim it, the later one plays', (devices) async {
    final MovingDevices(:phone, :tv) = devices;
    final id = phone.host.current!.id;
    unawaited(phone.move.choose(phone.to('tv')));
    await devices.pass(const Duration(seconds: 3));
    expect(tv.host.current, (id: id, epoch: 2));
    phone.play();
    phone.host.openAs(phone.session!.request, id: id, epoch: 5);
    await devices.pass(_half);
    expect(tv.plays, isFalse);
    expect(phone.plays, isTrue);
  });

  testMove('what plays on the TV goes on until the film is ready, and comes '
      'back when it cannot start', (devices) async {
    final MovingDevices(:phone, :tv) = devices;
    tv.play(at: const Duration(minutes: 30), source: 'other');
    await devices.pass(_half);
    final other = tv.session!.request;
    phone.move.opened();
    await devices.pass(_half);
    // Never beside what plays.
    expect(tv.engines, hasLength(1));
    tv.prepare = (e) => e.native.failOpen = true;
    unawaited(phone.move.choose(phone.to('tv')));
    await devices.pass(const Duration(seconds: 2));
    expect(tv.session!.request, same(other));
    expect(tv.session!.starts.values.single.inMinutes, 30);
    expect(phone.plays, isTrue);

    tv.prepare = (_) {};
    unawaited(phone.move.choose(phone.to('tv')));
    await devices.pass(const Duration(seconds: 4));
    expect(tv.session!.request, isNot(same(other)));
    expect(tv.plays, isTrue);
    expect(phone.session, isNull);
  });

  testMove('one prepared is let go when the picker closes', (devices) async {
    final MovingDevices(:phone, :tv) = devices;
    phone.move.opened();
    await devices.pass(_half);
    expect(tv.engines.single.disposed, isFalse);
    phone.move.closed(null);
    await devices.pass(_half);
    expect(tv.engines.single.disposed, isTrue);
    expect(phone.plays, isTrue);
  });

  testMove('choosing where it plays takes the choice back', (devices) async {
    final MovingDevices(:phone, :tv) = devices;
    tv.prepare = (e) => e.native.gate = Completer();
    unawaited(phone.move.choose(phone.to('tv')));
    await devices.pass(_half);
    unawaited(phone.move.choose(phone.to('phone')));
    tv.engines.single.native.gate!.complete();
    await devices.pass(const Duration(seconds: 3));
    expect(phone.plays, isTrue);
    expect(tv.session, isNull);
    expect(phone.place.preparing, isNull);
  });

  testMove('one that is out of reach says so and plays on', (devices) async {
    final phone = devices.phone;
    final from = phone.playing, tv = phone.to('tv');
    unawaited(phone.hub.links['tv']!.close());
    await devices.pass();
    unawaited(phone.move.move(from, tv));
    await devices.pass();
    expect(phone.place.failure!.reason, 'That device is not connected.');
    expect(phone.plays, isTrue);
  });

  testMove('a TV whose asking was lost never stops the phone', (devices) async {
    final MovingDevices(:phone, :tv) = devices;
    (tv.hub.links['phone']! as dynamic).drop = _drops(MoveCommand.offer);
    unawaited(phone.move.choose(phone.to('tv')));
    await devices.pass(const Duration(seconds: 7));
    expect(phone.place.failure!.reason, 'That device did not answer.');
    expect(phone.plays, isTrue);
  });
}

extension<T> on Future<T> {
  /// The answer, once the devices had time to give it.
  Future<T> timeoutAfter(MovingDevices devices) async {
    unawaited(then((_) {}));
    await devices.pass(const Duration(milliseconds: 100));
    return this;
  }
}
