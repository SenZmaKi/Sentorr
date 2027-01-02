import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../app/services.dart';
import '../shared/android_tv.dart';
import '../shared/persistence/json_file_store.dart';
import 'devices.dart';
import 'models.dart';
import 'service.dart';

final _log = Logger('sentorr.sync.nearby');

final nearbyDismissalsStoreProvider = Provider<JsonFileStore>(
  (ref) => JsonFileStore(ref.watch(appPathsProvider).nearbyDismissalsFile),
);

/// Devices the viewer does not want offered again, by id.
final nearbyDismissalsProvider =
    AsyncNotifierProvider<NearbyDismissals, Set<String>>(NearbyDismissals.new);

class NearbyDismissals extends AsyncNotifier<Set<String>> {
  static const _capacity = 200;

  @override
  Future<Set<String>> build() async {
    try {
      final json = await ref.watch(nearbyDismissalsStoreProvider).read();
      final ids = json?['dismissed'];
      return ids is List ? ids.whereType<String>().toSet() : const {};
    } catch (error) {
      _log.warning('Dismissed devices are unreadable; starting over', error);
      return const {};
    }
  }

  Future<void> add(String id) async {
    final all = [...?state.value?.where((e) => e != id), id];
    final kept = all.skip(all.length > _capacity ? all.length - _capacity : 0);
    state = AsyncData(kept.toSet());
    try {
      await ref.read(nearbyDismissalsStoreProvider).write({
        'version': 1,
        'dismissed': kept.toList(),
      });
    } catch (error) {
      _log.warning('Could not save a dismissed device', error);
    }
  }
}

/// A device on this network the viewer may want to add. None on a
/// television, which is asked from the other device instead.
final nearbyOfferProvider = Provider.autoDispose<NearbyDevice?>((ref) {
  // A build that does not say what it is cannot be asked either.
  final nearby = ref
      .watch(nearbyDevicesProvider)
      .values
      .where((d) => d.kind != null);
  if (nearby.isEmpty || isAndroidTv) return null;
  final devices = ref.watch(devicesProvider);
  final dismissed = ref.watch(nearbyDismissalsProvider).value;
  if (dismissed == null) return null;
  return nearby
      .where((d) => devices.byId(d.id) == null && !dismissed.contains(d.id))
      .firstOrNull;
});
