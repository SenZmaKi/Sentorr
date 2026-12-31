import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/sync/commands/latest.dart';
import 'package:sentorr/sync/commands/receiver.dart';
import 'package:sentorr/sync/commands/sender.dart';
import 'package:sentorr/sync/link/link.dart';

import '../../support/linked_devices.dart';
import '../../support/memory_links.dart';

extension on LinkedDevices {
  CommandSender get sender => phone.container.read(commandSenderProvider);
  void Function() handle(String name, CommandHandler handler) =>
      tv.container.read(commandReceiverProvider).handle(name, handler);
}

/// A result that can be looked at without waiting for it.
class _Outcome {
  _Outcome(Future<CommandResult> result) {
    result.then((r) => value = r);
  }
  CommandResult? value;
  CommandStatus? get status => value?.status;
}

const _second = Duration(seconds: 1);

void main() {
  testLinked('a command reaches its handler and its answer returns', (d) async {
    d.connect();
    d.handle('seek', (c) {
      return CommandReply.done({
        'position': c.arguments['to'],
        'from': c.deviceId,
        'epoch': c.epoch,
      });
    });
    d.handle('move', (_) => const CommandReply.refused('It moved on.'));
    final seek = _Outcome(
      d.sender.send('tv', 'seek', arguments: {'to': 5}, epoch: 3),
    );
    final move = _Outcome(d.sender.send('tv', 'move'));
    await d.pass();
    expect(seek.status, CommandStatus.done);
    expect(seek.value!.data, {'position': 5, 'from': 'phone', 'epoch': 3});
    expect(move.status, CommandStatus.refused);
    expect(move.value!.reason, 'It moved on.');
  });

  testLinked('a lost answer is asked for again and runs once', (d) async {
    final (toTv, toPhone) = d.connect();
    var runs = 0;
    d.handle('skip', (_) => CommandReply.done({'run': ++runs}));
    toPhone.drop = (_) => true;
    final skip = _Outcome(d.sender.send('tv', 'skip'));
    await d.pass(_second * 1.5);
    expect(skip.value, isNull);
    toPhone.drop = (_) => false;
    await d.pass(_second);
    expect(skip.value!.data, {'run': 1});
    expect(
      toTv.sentOf<CommandMessage>().map((c) => c.id).toSet(),
      hasLength(1),
    );
    expect(toTv.sent, hasLength(3));
  });

  testLinked('a command still running is joined over a new link', (d) async {
    final (toTv, _) = d.connect();
    final ready = Completer<void>();
    var runs = 0;
    d.handle('play', (_) async {
      runs++;
      await ready.future;
      return const CommandReply.done();
    });
    final play = _Outcome(d.sender.send('tv', 'play'));
    await d.pass();
    toTv.close();
    await d.pass(_second);
    final (_, toPhone) = d.connect();
    await d.pass();
    ready.complete();
    await d.pass();
    expect(play.status, CommandStatus.done);
    expect(runs, 1);
    expect(toPhone.sentOf<ResultMessage>(), hasLength(1));
  });

  testLinked('an answer lost with its link comes over the next', (d) async {
    final (toTv, toPhone) = d.connect();
    var runs = 0;
    d.handle('skip', (_) => CommandReply.done({'run': ++runs}));
    toPhone.drop = (_) => true;
    final skip = _Outcome(d.sender.send('tv', 'skip'));
    await d.pass();
    toTv.close();
    d.connect();
    await d.pass();
    expect(skip.value?.data, {'run': 1}, reason: 'at once, not on the timer');
    expect(runs, 1);
  });

  testLinked('two devices may use the same id', (d) async {
    var runs = 0;
    final receiver = d.tv.container.read(commandReceiverProvider);
    d.handle('skip', (_) {
      runs++;
      return const CommandReply.done();
    });
    const command = CommandMessage(id: 'a', name: 'skip', expires: _second);
    final (_, fromPhone) = d.connect();
    final (_, fromLaptop) = connectHubs(MemoryHub('laptop'), d.tv.hub);
    receiver
      ..linkMessage(fromPhone, command)
      ..linkMessage(fromLaptop, command)
      ..linkMessage(fromPhone, command);
    await d.pass();
    expect(runs, 2);
  });

  testLinked('without a link it fails at once', (d) async {
    final play = _Outcome(d.sender.send('tv', 'play'));
    await d.pass();
    expect(play.status, CommandStatus.unreachable);
    expect(play.value!.reason, isNotEmpty);
  });

  testLinked('it gives up, and never runs late', (d) async {
    final (toTv, _) = d.connect();
    var runs = 0;
    d.handle('play', (_) {
      runs++;
      return const CommandReply.done();
    });
    toTv.drop = (_) => true;
    final play = _Outcome(d.sender.send('tv', 'play', expires: _second * 3));
    await d.pass(_second * 2.5);
    expect(play.value, isNull);
    expect(
      toTv.sentOf<CommandMessage>().last.expires,
      _second,
      reason: 'a repeat carries only the time left',
    );
    await d.pass(_second);
    expect(play.status, CommandStatus.unanswered);
    toTv.close();
    d.connect();
    await d.pass(_second);
    expect(runs, 0);
  });

  testLinked('an expired command does not run', (d) async {
    final (_, toPhone) = d.connect();
    await d.pass();
    var ran = false;
    d.handle('play', (_) {
      ran = true;
      return const CommandReply.done();
    });
    d.tv.container
        .read(commandReceiverProvider)
        .linkMessage(
          toPhone,
          const CommandMessage(id: 'a', name: 'play', expires: Duration.zero),
        );
    await d.pass();
    expect(
      toPhone.sentOf<ResultMessage>().single.outcome,
      CommandOutcome.expired,
    );
    expect(ran, isFalse);
  });

  testLinked('unknown commands and failing handlers are answered', (d) async {
    d.connect();
    d.handle('delete', (_) => throw StateError('/private/path'));
    d.handle('odd', (_) => CommandReply.done({'bad': Object()}));
    final dance = _Outcome(d.sender.send('tv', 'dance'));
    final delete = _Outcome(d.sender.send('tv', 'delete'));
    final odd = _Outcome(d.sender.send('tv', 'odd'));
    await d.pass();
    expect(dance.status, CommandStatus.unsupported);
    expect(delete.status, CommandStatus.failed);
    expect(delete.value!.reason, isNot(contains('path')));
    expect(odd.status, CommandStatus.failed);
  });

  testLinked('answers are remembered for a while, not for ever', (d) async {
    final (_, toPhone) = d.connect();
    await d.pass();
    final receiver = d.tv.container.read(commandReceiverProvider);
    final runs = <Object?>[];
    d.handle('skip', (c) {
      runs.add(c.arguments['n']);
      return const CommandReply.done();
    });
    Future<void> ask(int n) async {
      receiver.linkMessage(
        toPhone,
        CommandMessage(
          id: '$n',
          name: 'skip',
          arguments: {'n': n},
          expires: _second,
        ),
      );
      await d.pass();
    }

    for (var n = 0; n <= CommandReceiver.maxRemembered; n++) {
      await ask(n);
    }
    runs.clear();
    await ask(CommandReceiver.maxRemembered);
    expect(runs, isEmpty);
    await ask(0);
    expect(runs, [0], reason: 'over the limit, the oldest goes');

    d.tv.hub.now += const Duration(minutes: 2);
    await ask(-1);
    await ask(CommandReceiver.maxRemembered);
    expect(runs, [0, -1, CommandReceiver.maxRemembered]);
  });

  testLinked('a drag sends ten a second and always its end', (d) async {
    final (toTv, _) = d.connect();
    final seeks = <Object?>[];
    d.handle('seek', (c) {
      seeks.add(c.arguments['to']);
      return const CommandReply.done();
    });
    final scrub = LatestCommand(d.sender, 'tv', 'seek');
    late _Outcome last;
    for (var i = 1; i <= 100; i++) {
      last = _Outcome(scrub.send({'to': i}));
      await d.pass(const Duration(milliseconds: 10));
    }
    await d.pass(settle);
    expect(seeks.first, 1);
    expect(seeks.last, 100);
    expect(seeks.length, lessThanOrEqualTo(11));
    expect(last.status, CommandStatus.done);

    // A lost seek is not repeated after a newer one.
    toTv.drop = (_) => true;
    final lost = _Outcome(scrub.send({'to': 200}));
    await d.pass(settle);
    toTv.drop = (_) => false;
    scrub.send({'to': 300});
    await d.pass(_second * 2);
    expect(lost.status, CommandStatus.superseded);
    expect(seeks, isNot(contains(200)));
    expect(seeks.last, 300);
  });
}
