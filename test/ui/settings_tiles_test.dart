import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/app/services.dart';
import 'package:sentorr/backup/notifier.dart';
import 'package:sentorr/notifications/notification_service.dart';
import 'package:sentorr/settings/models.dart';
import 'package:sentorr/settings/repository.dart';
import 'package:sentorr/shared/net/net.dart';
import 'package:sentorr/shared/persistence/json_file_store.dart';
import 'package:sentorr/ui/components/buttons.dart';
import 'package:sentorr/ui/pages/settings/sections/backup_section.dart';
import 'package:sentorr/ui/pages/settings/sections/notifications_section.dart';
import 'package:sentorr/ui/pages/settings/settings_group.dart';
import 'package:sentorr/ui/shared/theme/theme.dart';
import 'package:sentorr/ui/shared/title_format.dart';

class _MemorySettings extends SettingsRepository {
  _MemorySettings() : super(JsonFileStore(File('unused')));

  @override
  Future<void> save(AppSettings settings) async {}
}

class _BrokenBackup extends BackupNotifier {
  @override
  BackupState build() => const BackupState();

  @override
  Future<FileBackupResult> importFile() async =>
      (done: false, error: 'This is not a Sentorr backup.');
}

void main() {
  Future<void> pump(
    WidgetTester tester,
    Widget child, [
    List<Override> overrides = const [],
  ]) async {
    final network = NetworkClient(http2: false, logging: false);
    addTearDown(network.close);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          networkClientProvider.overrideWithValue(network),
          initialSettingsProvider.overrideWithValue(const AppSettings()),
          settingsRepositoryProvider.overrideWithValue(_MemorySettings()),
          ...overrides,
        ],
        child: MaterialApp(
          theme: buildSentorrTheme(Brightness.dark),
          home: Scaffold(body: SingleChildScrollView(child: child)),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('a setting that has no effect says why and takes no taps', (
    tester,
  ) async {
    var taps = 0;
    await pump(
      tester,
      SettingsTile(
        icon: Icons.sync,
        title: 'Sync every',
        subtitle: 'Minutes',
        disabledBecause: 'Google Drive is not connected',
        trailing: SButton(label: 'Change', onPressed: () => taps++),
      ),
    );
    expect(find.text('Google Drive is not connected'), findsOneWidget);
    await tester.tap(find.text('Change'), warnIfMissed: false);
    expect(taps, 0);
  });

  testWidgets('notifications the system blocks are pointed out', (
    tester,
  ) async {
    await pump(tester, const NotificationsSection(), [
      notificationsPermittedProvider.overrideWith((_) async => false),
    ]);
    expect(
      find.text("Your system isn't allowing notifications"),
      findsOneWidget,
    );
    expect(find.text('Allow'), findsOneWidget);
  });

  testWidgets('a failed import says so on its own row', (tester) async {
    await pump(tester, const BackupSection(), [
      backupProvider.overrideWith(_BrokenBackup.new),
    ]);
    await tester.tap(find.text('Import'));
    await tester.pumpAndSettle();
    final row = find.ancestor(
      of: find.text('This is not a Sentorr backup.'),
      matching: find.byType(SettingsTile),
    );
    expect(
      find.descendant(of: row, matching: find.text('Import')),
      findsOneWidget,
    );
  });

  test('a moment ago reads as such, not as a day', () {
    final now = DateTime.now();
    expect(agoLabel(now), 'just now');
    expect(agoLabel(now.subtract(const Duration(minutes: 5))), '5 minutes ago');
    expect(agoLabel(now.subtract(const Duration(hours: 1))), '1 hour ago');
    expect(
      agoLabel(now.subtract(const Duration(days: 400))),
      startsWith('on '),
    );
  });
}
