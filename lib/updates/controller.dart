import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'restore.dart';

import '../app/services.dart';
import '../downloads/android/service.dart';
import '../settings/notifier.dart';
import 'manifest_repository.dart';
import 'macos_update_bridge.dart';
import 'models.dart';
import 'platform_installer.dart';
import 'transfer.dart';
import 'update_repository.dart';

final updatesProvider = NotifierProvider<UpdateController, UpdateState>(
  UpdateController.new,
);
const _channel = String.fromEnvironment(
  'UPDATE_CHANNEL',
  defaultValue: 'stable',
);
const _channels = _channel == 'nightly'
    ? {'nightly'}
    : _channel == 'prerelease'
    ? {'stable', 'prerelease'}
    : {'stable'};
final _log = Logger('sentorr.updates');

class UpdateController extends Notifier<UpdateState> {
  final _mac = const MacOsUpdateBridge();
  UpdateRepository get _repository =>
      UpdateRepository(paths: ref.read(appPathsProvider));
  late UpdatePlatformInstaller _installer;
  CancelToken? _cancel;
  bool _busy = false;
  bool _disposed = false;

  @override
  UpdateState build() {
    _installer = UpdatePlatformInstaller.current();
    ref.listen(
      settingsProvider.select((s) => s.updates.automaticallyDownload),
      (_, enabled) {
        if (Platform.isMacOS) {
          unawaited(_mac.setAutomaticallyDownload(enabled));
        } else if (enabled && state.phase == UpdatePhase.available) {
          unawaited(download());
        }
      },
    );
    ref.onDispose(() {
      _disposed = true;
      _cancel?.cancel();
    });
    return const UpdateState();
  }

  Future<void> initialize() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (_disposed) return;
      state = state.copyWith(
        currentVersion: info.version,
        currentBuild: int.tryParse(info.buildNumber) ?? 0,
      );
      if (Platform.isMacOS) {
        final subscription = _mac.events.listen(_macEvent);
        ref.onDispose(() => unawaited(subscription.cancel()));
        await _mac.start(
          automaticallyDownload: ref
              .read(settingsProvider)
              .updates
              .automaticallyDownload,
        );
        return;
      }
      final restored = await restoreUpdate(
        repository: _repository,
        manifests: UpdateManifestRepository(
          paths: ref.read(appPathsProvider),
          dio: ref.read(networkClientProvider).dio,
        ),
        currentVersion: info.version,
        currentBuild: state.currentBuild,
        channels: _channels,
      );
      if (_disposed) return;
      if (restored != null) {
        state = state.copyWith(
          phase: UpdatePhase.ready,
          release: restored.release,
          artifact: restored.artifact,
        );
        return;
      }
      await _repository.clearPrepared();
      await check(userInitiated: false);
    } catch (error, stack) {
      _log.warning('Update setup failed', error, stack);
      if (!_disposed) {
        state = state.copyWith(
          phase: UpdatePhase.failed,
          error: error.toString(),
        );
      }
    }
  }

  Future<void> check({bool userInitiated = true}) async {
    if (_busy || state.phase == UpdatePhase.ready) return;
    _busy = true;
    state = state.copyWith(phase: UpdatePhase.checking, clearError: true);
    try {
      if (Platform.isMacOS) {
        await _mac.check();
        return;
      }
      if (state.currentVersion.isEmpty) {
        // A check from the UI can beat initialize() to the version.
        final info = await PackageInfo.fromPlatform();
        state = state.copyWith(
          currentVersion: info.version,
          currentBuild: int.tryParse(info.buildNumber) ?? 0,
        );
      }
      final manifest = await UpdateManifestRepository(
        paths: ref.read(appPathsProvider),
        dio: ref.read(networkClientProvider).dio,
      ).fetch();
      if (_disposed) return;
      final candidate = manifest.latestCompatible(
        currentVersion: state.currentVersion,
        currentBuild: state.currentBuild,
        channels: _channels,
      );
      if (candidate == null) {
        _log.fine('No newer $_channels release than ${state.currentVersion}');
      } else {
        _log.info(
          'Update ${candidate.release.displayVersion} '
          '(${candidate.release.channel}) is available',
        );
      }
      // A pulled release must not linger for retry() to download.
      state = state.copyWith(
        phase: candidate == null ? UpdatePhase.idle : UpdatePhase.available,
        release: candidate?.release,
        artifact: candidate?.artifact,
        clearRelease: candidate == null,
        clearError: true,
      );
      if (candidate != null &&
          ref.read(settingsProvider).updates.automaticallyDownload) {
        Future.microtask(download);
      }
    } catch (error, stack) {
      _log.warning(
        'Update check failed (${userInitiated ? 'manual' : 'automatic'})',
        error,
        stack,
      );
      if (!_disposed) {
        state = state.copyWith(
          phase: userInitiated ? UpdatePhase.failed : UpdatePhase.idle,
          error: userInitiated ? error.toString() : null,
          clearError: !userInitiated,
        );
      }
    } finally {
      _busy = false;
    }
  }

  Future<void> download() async {
    if (_busy || state.phase != UpdatePhase.available) return;
    if (Platform.isMacOS) {
      await _mac.download();
      return;
    }
    final release = state.release!, artifact = state.artifact!;
    _busy = true;
    final cancel = _cancel = CancelToken();
    state = state.copyWith(
      phase: UpdatePhase.downloading,
      bytesReceived: 0,
      totalBytes: artifact.sizeBytes,
      clearError: true,
    );
    try {
      if (Platform.isAndroid) {
        await ref.read(downloadServiceProvider).protectUpdate();
      }
      final file =
          await UpdateTransfer(
            ref.read(networkClientProvider).dio,
            _repository,
          ).download(
            release,
            artifact,
            cancelToken: cancel,
            onVerifying: () {
              if (!_disposed) {
                state = state.copyWith(phase: UpdatePhase.verifying);
              }
            },
            onProgress: (n, total) {
              if (!_disposed) {
                state = state.copyWith(bytesReceived: n, totalBytes: total);
              }
            },
          );
      if (_disposed) return;
      await _repository.savePrepared(
        PreparedUpdate(
          version: release.version.toString(),
          build: release.build,
          artifact: artifact,
          filePath: file.path,
          platformPrepared: false,
        ),
      );
      _log.info('Update ${release.displayVersion} downloaded and verified');
      state = state.copyWith(phase: UpdatePhase.ready);
    } catch (error, stack) {
      if (error is DioException && CancelToken.isCancel(error)) {
        _log.info('Update download cancelled');
      } else {
        _log.warning('Update download failed', error, stack);
      }
      if (!_disposed) {
        state = state.copyWith(
          phase: (error is DioException && CancelToken.isCancel(error))
              ? UpdatePhase.available
              : UpdatePhase.failed,
          error: (error is DioException && CancelToken.isCancel(error))
              ? null
              : error.toString(),
          clearError: (error is DioException && CancelToken.isCancel(error)),
        );
      }
    } finally {
      _busy = false;
      _cancel = null;
    }
  }

  void cancelDownload() {
    if (Platform.isMacOS) {
      unawaited(_mac.cancelDownload());
    } else {
      _cancel?.cancel();
    }
  }

  Future<UpdateInstallDisposition?> installAndRestart() async {
    if (_busy || state.phase != UpdatePhase.ready) return null;
    _busy = true;
    state = state.copyWith(phase: UpdatePhase.installing, clearError: true);
    try {
      if (Platform.isMacOS) {
        await _mac.installAndRestart();
        return UpdateInstallDisposition.applicationWillRestart;
      }
      final release = state.release!, artifact = state.artifact!;
      final file = _repository.artifactFile(artifact);
      await verifyArtifact(file, artifact);
      // Replacement is delayed until the viewer chooses Restart.
      await _installer.prepare(file, release);
      final disposition = await _installer.installAndRestart(file, release);
      if (disposition == UpdateInstallDisposition.externalInstallerOpened) {
        state = state.copyWith(phase: UpdatePhase.ready);
      }
      _log.info('Update installer handed off: ${disposition.name}');
      return disposition;
    } catch (error, stack) {
      _log.warning('Update install failed', error, stack);
      state = state.copyWith(
        phase: UpdatePhase.failed,
        error: error.toString(),
      );
      return null;
    } finally {
      _busy = false;
    }
  }

  Future<void> retry() async {
    if (state.release != null) {
      state = state.copyWith(phase: UpdatePhase.available);
      await download();
    } else {
      await check();
    }
  }

  void _macEvent(Map<String, Object?> event) {
    if (_disposed) return;
    state = applyMacUpdateEvent(state, event, channel: _channel);
  }
}
