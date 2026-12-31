import 'dart:io';

import '../../shared/application_identity.dart';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:launch_at_startup/launch_at_startup.dart';

class LaunchAtStartupManager {
  static LaunchAtStartupManager? _instance;

  bool _configured = false;

  /// Told to a launch at sign-in, to tell it from one by the viewer.
  static const _argument = '--launched-at-startup';

  static LaunchAtStartupManager getInstance() {
    _instance ??= LaunchAtStartupManager();
    return _instance!;
  }

  /// Whether signing in started this run, given its [arguments]. macOS passes
  /// none to login items, and says so itself.
  static Future<bool> launchedBySignIn(List<String> arguments) async {
    if (!supportsLaunchAtStartup) return false;
    if (!Platform.isMacOS) return arguments.contains(_argument);
    return await const MethodChannel('sentorr/startup')
            .invokeMethod<bool>('launchedAtLogin') ??
        false;
  }

  Future<void> init(bool enabled) async {
    if (!supportsLaunchAtStartup) return;
    _configure();
    await setEnabled(enabled);
  }

  Future<void> setEnabled(bool enabled) async {
    if (!supportsLaunchAtStartup) return;
    _configure();
    if (enabled) {
      await launchAtStartup.enable();
    } else {
      await launchAtStartup.disable();
    }
  }

  void _configure() {
    if (_configured) return;
    launchAtStartup.setup(
      appName: ApplicationIdentity.name,
      appPath: Platform.resolvedExecutable,
      packageName: ApplicationIdentity.packageName,
      args: const [_argument],
    );
    _configured = true;
  }
}

bool get supportsLaunchAtStartup =>
    !kIsWeb && (Platform.isLinux || Platform.isMacOS || Platform.isWindows);
