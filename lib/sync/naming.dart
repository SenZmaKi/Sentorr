import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'commands/receiver.dart';
import 'devices.dart';
import 'models.dart';

/// Renames the device it is sent to, as its own settings would.
const renameCommand = 'device.rename';

/// Read before `linkLayerProvider`, so the command finds its handler.
final namingProvider = Provider<void>((ref) {
  ref.onDispose(
    ref.read(commandReceiverProvider).handle(renameCommand, (command) async {
      final name = command.arguments['name'];
      if (name is! String || !validDeviceName(name)) {
        return const CommandReply.refused('That is not a name.');
      }
      await ref.read(devicesProvider.notifier).rename(name);
      return const CommandReply.done();
    }),
  );
});

const _unnamed = 'TV', _nightly = ' (Nightly)';

/// What to call a television whose own name is [name]: makers often leave a
/// model code there, which says nothing to a viewer.
String tvName(String? name) =>
    name == null || _modelCode.hasMatch(name) ? _unnamed : name;

/// "sdk_google_atv64_arm64", "AFTMM", "55PUS8507/12".
final _modelCode = RegExp(
  r'_|^AFT[A-Z0-9]+$|^(?=.*\d)[A-Z0-9][A-Z0-9/.-]{4,}$',
);

/// Whether [name] is only what every such television is called.
bool isUnnamedTv(String name) =>
    name == _unnamed || name == '$_unnamed$_nightly';

/// [room]'s television, keeping what tells a nightly build apart from
/// [name].
String roomTv(String room, String name) =>
    '$room TV${name.endsWith(_nightly) ? _nightly : ''}';
