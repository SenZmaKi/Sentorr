import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/ui/shared/desktop_tray_controller.dart';
import 'package:tray_manager/tray_manager.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'replaces previous icon and detaches plugin listeners on quit',
    () async {
      const channel = MethodChannel('tray_manager');
      const codec = StandardMethodCodec();
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final calls = <String>[];
      Map<dynamic, dynamic>? menu;
      String? iconPath;
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        if (call.method == 'setIcon') {
          iconPath = (call.arguments as Map)['iconPath'] as String;
        }
        if (call.method == 'setContextMenu') {
          menu = (call.arguments as Map)['menu'] as Map;
        }
        return null;
      });
      final controller = DesktopTrayController();
      addTearDown(() async {
        await controller.dispose();
        messenger.setMockMethodCallHandler(channel, null);
        DesktopTrayController.termination.setMethodCallHandler(null);
        DesktopTrayController.reopen.setMethodCallHandler(null);
      });
      var checks = 0;
      await controller.initialize(
        initialIcon: 'assets/images/tray-light.png',
        quit: () async {},
        prepareToQuit: () async {},
        checkFollowedSeries: () async {
          checks++;
        },
      );
      expect(calls.take(2), ['destroy', 'setIcon']);
      expect(
        iconPath,
        endsWith(
          Platform.isMacOS
              ? 'assets/images/tray-template.png'
              : 'assets/images/tray-light.png',
        ),
      );
      expect(trayManager.hasListeners, true);
      final items = menu!['items'] as List;
      final checkItem = items.cast<Map>().firstWhere(
        (item) => item['key'] == 'check',
      );
      final reply = Completer<void>();
      messenger.handlePlatformMessage(
        channel.name,
        codec.encodeMethodCall(
          MethodCall('onTrayMenuItemClick', {'id': checkItem['id']}),
        ),
        (_) => reply.complete(),
      );
      await reply.future;
      expect(checks, 1);
      await controller.dispose();
      expect(calls.last, 'destroy');
      expect(trayManager.hasListeners, false);
      controller.onTrayMenuItemClick(MenuItem(key: 'check', label: 'Check'));
      expect(checks, 1);
    },
  );
  test('late tray initialization stays disposed', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = MethodChannel('tray_manager');
    final entered = Completer<void>(), release = Completer<void>();
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      if (call.method == 'setIcon' && !entered.isCompleted) {
        entered.complete();
        await release.future;
      }
      return null;
    });
    final tray = DesktopTrayController();
    final initializing = tray.initialize(
      quit: () async {},
      prepareToQuit: () async {},
      checkFollowedSeries: () async {},
    );
    await entered.future;
    await tray.dispose();
    expect(tray.canHideWindow, false);
    release.complete();
    await initializing;
    expect(tray.canHideWindow, false);
    expect(trayManager.hasListeners, false);
    final before = calls.length;
    await tray.dispose();
    expect(calls.length, before);
    messenger.setMockMethodCallHandler(channel, null);
    DesktopTrayController.termination.setMethodCallHandler(null);
    DesktopTrayController.reopen.setMethodCallHandler(null);
  });
}
