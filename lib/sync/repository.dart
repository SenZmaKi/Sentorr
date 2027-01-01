import 'package:logging/logging.dart';

import '../shared/persistence/json_file_store.dart';
import 'identity.dart';
import 'models.dart';

final _log = Logger('sentorr.sync.devices');

/// This device's identity and the devices it is paired with.
class DevicesRepository {
  DevicesRepository(this.store);
  final JsonFileStore store;

  /// The saved identity, or a new one saved now.
  Future<({DeviceIdentity identity, List<PairedDevice> devices})> load() async {
    final json = await store.read();
    var saved = DeviceIdentity.fromJson(json?['identity']);
    if (saved != null && !_loads(saved)) {
      // Its certificate or key is unreadable, so TLS could never start.
      _log.warning('This device\'s identity is unreadable; making a new one');
      saved = null;
    }
    final devices = json?['devices'];
    final records = devices is List ? devices : const [];
    final paired = [
      for (final record in records)
        if (PairedDevice.fromJson(record) case final d?
            when isCertificatePem(d.certificatePem))
          d,
    ];
    if (paired.length != records.length) {
      _log.warning(
        'Skipped ${records.length - paired.length} unreadable paired '
        'device record(s)',
      );
    }
    final identity =
        saved ?? DeviceIdentity.generate(await defaultDeviceName());
    if (saved == null) await save(identity, paired);
    return (identity: identity, devices: paired);
  }

  static bool _loads(DeviceIdentity identity) {
    try {
      identity.context();
      fingerprintOfPem(identity.certificatePem);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> save(DeviceIdentity identity, List<PairedDevice> devices) =>
      store.write({
        'version': 1,
        'identity': identity.toJson(),
        'devices': [for (final d in devices) d.toJson()],
      });
}
