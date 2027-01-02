import 'dart:convert';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import 'household.dart';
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

/// Who was removed from the household, as saved.
final initialHouseholdProvider = Provider<Household>((_) => const Household());

class DevicesState {
  const DevicesState(
    this.identity,
    this.paired, [
    this.household = const Household(),
  ]);

  /// This device.
  final DeviceIdentity identity;

  /// The devices it syncs with, in pairing order.
  final List<PairedDevice> paired;
  final Household household;

  DevicesState copyWith({
    DeviceIdentity? identity,
    List<PairedDevice>? paired,
    Household? household,
  }) => DevicesState(
    identity ?? this.identity,
    paired ?? this.paired,
    household ?? this.household,
  );

  /// Equal while who is trusted, and since when, is.
  String get fingerprint => jsonEncode([
    for (final d in paired) [d.id, d.stamp],
    household.toJson(),
  ]);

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
    return DevicesState(
      initial.identity,
      initial.devices,
      ref.watch(initialHouseholdProvider),
    );
  }

  Future<void> rename(String name) => _serial(() {
    final trimmed = name.trim();
    if (trimmed.isEmpty || trimmed == state.identity.name) {
      return Future.value();
    }
    return _commit(state.copyWith(identity: state.identity.named(trimmed)));
  });

  /// Saves [device], replacing an earlier pairing with it, unless [valid]
  /// fails before it is published. Whether it was added.
  Future<bool> add(PairedDevice device, {bool Function()? valid}) async {
    var added = false;
    await _serial(() async {
      bool current() => ref.mounted && (valid?.call() ?? true);
      if (!current()) return;
      // Later than any removal of it or of this device, so both stand.
      DevicesState joined(DevicesState from) {
        final household = from.household;
        final removed = {...household.removed};
        final stamp = stampAfter(removed.remove(device.id) ?? 0);
        return from.copyWith(
          paired: [
            for (final d in from.paired)
              if (d.id != device.id) d,
            device.copyWith(stamp: stamp),
          ],
          household: Household(
            joined: stampAfter(household.joined),
            removed: removed,
          ),
        );
      }

      await _save(joined(state));
      if (!current()) {
        // Ended while saving: put the saved list back as it was.
        _log.info('Pairing with ${device.name} ended while saving; undoing');
        await _save(state);
        return;
      }
      _removed.remove(device.id);
      _log.info('Paired with ${device.name} (${device.id})');
      state = joined(state);
      added = true;
    });
    return added;
  }

  /// Revokes [id] at once, before its removal is saved, so nothing it
  /// sends meanwhile is still accepted. Other members hear of it.
  Future<void> remove(String id) {
    _log.info('Unpaired $id');
    if (ref.mounted) {
      final device = state.byId(id);
      _revoke({id}, {if (device != null) id: stampAfter(device.stamp)});
    }
    return _saveRemoval(id);
  }

  /// Revokes everyone, as this device was removed from the household.
  Future<void> leave() {
    _log.info('Left the household');
    if (ref.mounted) _revoke({for (final d in state.paired) d.id}, const {});
    return _saveRemoval('everyone');
  }

  void _revoke(Set<String> ids, Map<String, int> removed) {
    _removed.addAll(ids);
    final paired = [
      for (final d in state.paired)
        if (!ids.contains(d.id)) d,
    ];
    state = state.copyWith(
      paired: paired,
      household: Household(
        joined: state.household.joined,
        // Alone, there is no one left to tell. What a removed device went on
        // to remove must not reach a household it joins later.
        removed: paired.isEmpty
            ? const {}
            : {...state.household.removed, ...removed},
      ),
    );
  }

  Future<void> _saveRemoval(String whose) => _serial(() async {
    try {
      await _commit(state);
    } catch (error) {
      _log.warning("Couldn't save unpairing $whose; it stays revoked", error);
      rethrow;
    }
  });

  /// Takes what [from] knows of the household and this device does not.
  Future<HouseholdChange> merge(
    HouseholdRoster theirs, {
    required String from,
  }) async {
    var change = const HouseholdChange();
    await _serial(() async {
      // Removed since it said so.
      if (state.byId(from) == null) return;
      final me = state.identity.id;
      final said = {for (final d in theirs.devices) d.id: d};
      final joined = max(state.household.joined, said[me]?.stamp ?? 0);
      if ((theirs.removed[me] ?? -1) >= joined) {
        final dropped = state.paired;
        change = HouseholdChange(dropped: dropped, left: true);
        _log.info('$from says this device was removed');
        _revoke({for (final d in dropped) d.id}, const {});
        return _save(state);
      }
      final removed = {...state.household.removed};
      for (final MapEntry(key: id, value: stamp) in theirs.removed.entries) {
        if (id != me) removed[id] = max(stamp, removed[id] ?? 0);
      }
      int stampOf(PairedDevice d) => max(d.stamp, said[d.id]?.stamp ?? 0);
      bool gone(PairedDevice d) => (removed[d.id] ?? -1) >= stampOf(d);
      final dropped = state.paired.where(gone).toList();
      final added = [
        for (final d in theirs.devices)
          if (d.id != me && state.byId(d.id) == null && !gone(d)) d,
      ];
      if (dropped.isNotEmpty) {
        _log.info('$from removed ${dropped.map((d) => d.name).join(', ')}');
        _revoke(
          {for (final d in dropped) d.id},
          {for (final d in dropped) d.id: removed[d.id]!},
        );
      }
      if (added.isNotEmpty) {
        _log.info('$from added ${added.map((d) => d.name).join(', ')}');
        _removed.removeAll(added.map((d) => d.id));
      }
      final paired = [
        for (final d in state.paired) d.copyWith(stamp: stampOf(d)),
        ...added,
      ];
      removed.removeWhere((id, _) => paired.any((d) => d.id == id));
      final next = state.copyWith(
        paired: paired,
        household: Household(
          joined: joined,
          removed: paired.isEmpty ? const {} : removed,
        ),
      );
      change = HouseholdChange(added: added, dropped: dropped);
      if (next.fingerprint != state.fingerprint) await _commit(next);
    });
    return change;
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
          state.copyWith(
            paired: [for (final d in state.paired) d.id == id ? next : d],
          ),
        );
      });

  Future<void> _serial(Future<void> Function() change) {
    final operation = _pending.then((_) async {
      if (ref.mounted) await change();
    });
    _pending = operation.then<void>((_) {}, onError: (Object _) {});
    return operation;
  }

  Future<void> _save(DevicesState next) =>
      _repository.save(next.identity, next.paired, next.household);

  Future<void> _commit(DevicesState next) async {
    await _save(next);
    if (!ref.mounted) return;
    // Something unpaired while this saved stays unpaired.
    final paired = [
      for (final d in next.paired)
        if (!_removed.contains(d.id)) d,
    ];
    state = next.copyWith(
      paired: paired,
      household: paired.length == next.paired.length
          ? next.household
          : state.household,
    );
  }
}
