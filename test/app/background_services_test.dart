import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/app/background_services.dart';
import 'package:sentorr/backup/notifier.dart';
import 'package:sentorr/following/auto_downloads.dart';
import 'package:sentorr/following/release_alerts.dart';
import 'package:sentorr/library/integrity_audit.dart';
import 'package:sentorr/library/offline_warmup.dart';
import 'package:sentorr/smart_downloads/controller.dart';

final _stopped = <String>[];

class _Smart extends SmartDownloads {
  _Smart(super.ref);
  @override
  void dispose() {
    _stopped.add('smart');
    super.dispose();
  }
}

class _Auto extends AutoDownloads {
  _Auto(super.ref);
  @override
  void dispose() {
    _stopped.add('auto');
    super.dispose();
  }
}

class _Alerts extends ReleaseAlerts {
  _Alerts(super.ref);
  @override
  void dispose() {
    _stopped.add('alerts');
    super.dispose();
  }
}

class _Audit extends IntegrityAudit {
  _Audit(super.ref);
  @override
  void dispose() {
    _stopped.add('audit');
    super.dispose();
  }
}

class _Backup extends BackupNotifier {
  @override
  BackupState build() => const BackupState();

  @override
  void stop() => _stopped.add('backup');
}

void main() {
  test('every background service stops, even when one fails', () async {
    _stopped.clear();
    var warmups = 0;
    final container = ProviderContainer(
      overrides: [
        smartDownloadsProvider.overrideWith((ref) {
          final smart = _Smart(ref);
          ref.onDispose(smart.dispose);
          return smart;
        }),
        // A failing stage must not keep the rest running.
        autoDownloadsProvider.overrideWith((ref) => throw StateError('x')),
        releaseAlertsProvider.overrideWith((ref) => _Alerts(ref)),
        backupProvider.overrideWith(_Backup.new),
        offlineWarmupProvider.overrideWith((ref) {
          warmups++;
          ref.onDispose(() => _stopped.add('warmup'));
        }),
        integrityAuditProvider.overrideWith((ref) => _Audit(ref)),
      ],
    );
    addTearDown(container.dispose);
    container.read(offlineWarmupProvider);
    await stopBackgroundServices(container);
    expect(_stopped, ['smart', 'alerts', 'backup', 'warmup', 'audit']);
    // Disposed, not restarted.
    expect(warmups, 1);
  });

  test('auto downloads stop too', () async {
    _stopped.clear();
    final container = ProviderContainer(
      overrides: [
        smartDownloadsProvider.overrideWith((ref) => _Smart(ref)),
        autoDownloadsProvider.overrideWith((ref) => _Auto(ref)),
        releaseAlertsProvider.overrideWith((ref) => _Alerts(ref)),
        backupProvider.overrideWith(_Backup.new),
        integrityAuditProvider.overrideWith((ref) => _Audit(ref)),
      ],
    );
    addTearDown(container.dispose);
    await stopBackgroundServices(container);
    expect(_stopped, ['smart', 'auto', 'alerts', 'backup', 'audit']);
  });
}
