import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import 'identity.dart';
import 'models.dart';
import 'repository.dart';

final _log = Logger('sentorr.sync.devices');

final devicesRepositoryProvider = Provider<DevicesRepository>(
  (ref) =>
      throw StateError('Bootstrap must override devicesRepositoryProvider'),
);
final initialDevicesProvider =
    Provider<({DeviceIdentity identity, List<PairedDevice> devices})>(
      (ref) =>
          throw StateError('Bootstrap must override initialDevicesProvider'),
    );

class DevicesState {
  const DevicesState(this.identity, this.paired);

  /// This device.
  final DeviceIdentity identity;

  /// The devices it syncs with, in pairing order.
  final List<PairedDevice> paired;

  PairedDevice? byId(String id) => paired.where((d) => d.id == id).firstOrNull;

  PairedDevice? byFingerprint(String fingerprint) =>
      paired.where((d) => d.fingerprint == fingerprint).firstOrNull;
}

/// This device's identity and the devices paired with it, saved as they
/// change.
final devicesProvider = NotifierProvider<DevicesNotifier, DevicesState>(
  DevicesNotifier.new,
);

class DevicesNotifier extends Notifier<DevicesState> {
  late DevicesRepository _repository;
  Future<void> _pending = Future.value();

  /// Unpaired before their removal was saved; never published again.
  final _removed = <String>{};

  @override
  DevicesState build() {
    _repository = ref.watch(devicesRepositoryProvider);
    final initial = ref.watch(initialDevicesProvider);
    return DevicesState(initial.identity, initial.devices);
  }

  Future<void> rename(String name) => _serial(() {
    final trimmed = name.trim();
    if (trimmed.isEmpty || trimmed == state.identity.name) {
      return Future.value();
    }
    return _commit(DevicesState(state.identity.named(trimmed), state.paired));
  });

  /// Saves [device], replacing an earlier pairing with it, unless [valid]
  /// fails before it is published. Whether it was added.
  Future<bool> add(PairedDevice device, {bool Function()? valid}) async {
    var added = false;
    await _serial(() async {
      bool current() => ref.mounted && (valid?.call() ?? true);
      if (!current()) return;
      final before = state;
      await _repository.save(before.identity, [
        for (final d in before.paired)
          if (d.id != device.id) d,
        device,
      ]);
      if (!current()) {
        // Ended while saving: put the saved list back as it was.
        _log.info('Pairing with ${device.name} ended while saving; undoing');
        await _repository.save(state.identity, state.paired);
        return;
      }
      _removed.remove(device.id);
      _log.info('Paired with ${device.name} (${device.id})');
      state = DevicesState(state.identity, [
        for (final d in state.paired)
          if (d.id != device.id) d,
        device,
      ]);
      added = true;
    });
    return added;
  }

  /// Revokes [id] at once, before its removal is saved, so nothing it
  /// sends meanwhile is still accepted.
  Future<void> remove(String id) {
    _log.info('Unpaired $id');
    _removed.add(id);
    if (ref.mounted) {
      state = DevicesState(state.identity, [
        for (final d in state.paired)
          if (d.id != id) d,
      ]);
    }
    return _serial(() async {
      try {
        await _commit(DevicesState(state.identity, state.paired));
      } catch (error) {
        _log.warning("Couldn't save unpairing $id; it stays revoked", error);
        rethrow;
      }
    });
  }

  /// Changes [id]'s record; nothing when it is not paired or unchanged.
  Future<void> update(String id, PairedDevice Function(PairedDevice) change) =>
      _serial(() {
        final device = state.byId(id);
        if (device == null) return Future.value();
        final next = change(device);
        if (next.toJson().toString() == device.toJson().toString()) {
          return Future.value();
        }
        return _commit(
          DevicesState(state.identity, [
            for (final d in state.paired) d.id == id ? next : d,
          ]),
        );
      });

  Future<void> _serial(Future<void> Function() change) {
    final operation = _pending.then((_) async {
      if (ref.mounted) await change();
    });
    _pending = operation.then<void>((_) {}, onError: (Object _) {});
    return operation;
  }

  Future<void> _commit(DevicesState next) async {
    await _repository.save(next.identity, next.paired);
    if (!ref.mounted) return;
    // Something unpaired while this saved stays unpaired.
    state = DevicesState(next.identity, [
      for (final d in next.paired)
        if (!_removed.contains(d.id)) d,
    ]);
  }
}
