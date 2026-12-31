import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/sync/commands/receiver.dart';
import 'package:sentorr/sync/commands/sender.dart';
import 'package:sentorr/sync/live/publisher.dart';
import 'package:sentorr/sync/live/topic.dart';

import '../harness.dart';
import 'link_harness.dart';

/// Topics and commands over the real connection rather than a pretend one.
void main() {
  test('a phone follows and drives a TV, through a lost link', () async {
    final phone = await syncDevice('Phone'), tv = await syncDevice('TV');
    final level = LiveTopic<int>(
      'level',
      encode: (v) => {'level': v},
      decode: (json) => json['level'] as int?,
    );
    final published = tv.read(livePublisherProvider).publish(level, 30);
    final shown = phone.listen(level.from(idOf(tv)), (_, _) {});

    var runs = 0;
    final started = Completer<void>(), finish = Completer<void>();
    tv.read(commandReceiverProvider).handle('level', (command) async {
      runs++;
      started.complete();
      await finish.future;
      published.update(command.arguments['level'] as int);
      return const CommandReply.done();
    });

    await pair(phone, tv);
    await until(() => linked(phone, tv) && shown.read() == 30);
    await settled(phone, tv);

    final result = phone
        .read(commandSenderProvider)
        .send(idOf(tv), 'level', arguments: {'level': 45});
    await started.future;
    final lost = linkTo(phone, tv);
    await lost.close();
    await until(() => linked(phone, tv) && !identical(linkTo(phone, tv), lost));
    finish.complete();

    expect((await result).status, CommandStatus.done);
    await until(() => shown.read() == 45);
    expect(runs, 1);
  });
}
