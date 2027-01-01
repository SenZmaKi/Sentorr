import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/sync/commands/sender.dart';
import 'package:sentorr/sync/devices.dart';
import 'package:sentorr/sync/session/commands.dart';
import 'package:sentorr/sync/session/device_info.dart';
import 'package:sentorr/sync/session/linked_sessions.dart';
import 'package:sentorr/sync/session/session_host.dart';
import 'package:sentorr/sync/session/shared_session.dart';
import 'package:sentorr/sync/session/this_device.dart';

import '../../support/fake_controls.dart';
import '../../support/open_player.dart';
import '../harness.dart';
import '../link/link_harness.dart';

void main() {
  test('a phone sees and pauses a TV over the real link', () async {
    final phone = await syncDevice('Phone');
    final tv = await syncDevice(
      'TV',
      overrides: [deviceKindProvider.overrideWithValue(() => DeviceKind.tv)],
    );
    final controls = FakeControls(openPlayer());
    tv.read(sessionHostProvider).attach(controls);
    final info = phone.listen(deviceInfoTopic.from(idOf(tv)), (_, _) {});
    SharedSession? seen() => phone.read(linkedSessionsProvider)[idOf(tv)];

    await pair(phone, tv);
    await until(() => linked(phone, tv) && seen() != null);
    await settled(phone, tv);
    expect((info.read()!.name, info.read()!.kind), ('TV', DeviceKind.tv));
    await tv.read(devicesProvider.notifier).rename('Bedroom');
    await until(() => info.read()?.name == 'Bedroom');
    // And keeps it for when that one is away.
    await until(
      () => phone.read(devicesProvider).byId(idOf(tv))!.name == 'Bedroom',
    );

    await until(() => linkTo(phone, tv).clockOffset != null);
    final position = hubOf(phone).positionOf(idOf(tv), seen()!);
    expect(position, greaterThan(const Duration(minutes: 10)));
    expect(position, lessThan(const Duration(minutes: 10, seconds: 10)));

    final session = seen()!;
    final result = await phone
        .read(commandSenderProvider)
        .send(
          idOf(tv),
          SessionCommand.pause,
          arguments: {SessionCommand.session: session.id},
          epoch: session.epoch,
        );
    expect(result.status, CommandStatus.done);
    await until(() => seen()?.status == SessionStatus.paused);
    expect(controls.commands, ['pause']);

    await linkTo(phone, tv).close();
    await until(() => seen() == null);
    await until(() => seen()?.id == session.id);
  });

  test('a device is named for what it is', () {
    DeviceKind kind(TargetPlatform platform, double side, {bool tv = false}) =>
        deviceKind(platform, tv: tv, shortestSide: side);
    expect(kind(TargetPlatform.android, 540, tv: true), DeviceKind.tv);
    expect(kind(TargetPlatform.android, 411), DeviceKind.phone);
    expect(kind(TargetPlatform.android, 800), DeviceKind.tablet);
    expect(kind(TargetPlatform.macOS, 400), DeviceKind.computer);
  });
}
