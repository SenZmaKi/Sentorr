import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/app/services.dart';
import 'package:sentorr/app/settings_reset.dart';
import 'package:sentorr/downloads/manager.dart';
import 'package:sentorr/downloads/queue.dart';
import 'package:sentorr/downloads/repository.dart';
import 'package:sentorr/library/budget.dart';
import 'package:sentorr/library/models.dart';
import 'package:sentorr/library/notifier.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/settings/models.dart';
import 'package:sentorr/settings/notifier.dart';
import 'package:sentorr/shared/persistence/json_file_store.dart';
import 'package:sentorr/ui/pages/settings/sections/reset_settings.dart';

import '../support/fake_download_torrents.dart';
import '../support/fake_imdb.dart';
import '../support/fake_library.dart';
import '../support/fake_torrents.dart';

const _gb = DownloadPreferences.gigabyte;

/// Applies changes at once, without the settings file or side effects.
class _Settings extends SettingsNotifier {
  @override
  Future<void> update(AppSettings Function(AppSettings current) change) async =>
      state = change(state);
}

void main() {
  late Directory root;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('sentorr-reset-');
  });
  tearDown(() => root.delete(recursive: true));

  LibraryEntry entry(int n, LibraryOrigin origin) {
    final path = '${root.path}/$n.mkv';
    File(path).writeAsStringSync('video');
    return LibraryEntry(
      item: PlaybackItem(title: fakeTitle(n)),
      downloadId: 'gone-$n',
      release: fakeRelease(n),
      fileIndex: 0,
      path: path,
      addedAt: DateTime(2026),
      origin: origin,
      bytes: 4 * _gb,
    );
  }

  test('smart downloads become the viewer\'s and the budget stays', () async {
    final c = ProviderContainer(
      overrides: [
        initialSettingsProvider.overrideWithValue(
          const AppSettings(
            smart: SmartDownloadSettings(enabled: true),
            downloads: DownloadPreferences(budgetBytes: 10 * _gb, maxSeeds: 2),
          ),
        ),
        settingsProvider.overrideWith(_Settings.new),
        ...libraryOverrides([
          entry(1, LibraryOrigin.manual),
          entry(2, LibraryOrigin.smart),
          entry(3, LibraryOrigin.smart),
        ]),
        downloadQueueProvider.overrideWithValue(
          DownloadQueue(
            FakeTorrents(),
            DownloadRepository(JsonFileStore(File('${root.path}/q.json'))),
          ),
        ),
        downloadsProvider.overrideWith((ref) => Stream.value(const [])),
        downloadsDirectoryProvider.overrideWithValue(root.path),
      ],
    );
    addTearDown(c.dispose);
    c.listen(downloadsProvider, (_, _) {});
    await c.read(downloadsProvider.future);
    final reset = c.read(settingsResetProvider);

    final impact = await reset.impact();
    expect(impact.handed, 2);
    expect(impact.unfinished, 0);
    expect(impact.yours, 12 * _gb);
    expect(impact.overBudget, isTrue);

    expect(await reset.reset(), 2);
    expect([
      for (final e in c.read(libraryProvider)) e.origin,
    ], everyElement(LibraryOrigin.manual));
    final settings = c.read(settingsProvider);
    expect(settings.smart.enabled, isFalse);
    expect(settings.downloads.budgetBytes, 10 * _gb);
    expect(settings.downloads.maxSeeds, const DownloadPreferences().maxSeeds);
  });

  group('the confirmation', () {
    ResetImpact impact({
      bool smartOn = true,
      int handed = 0,
      int unfinished = 0,
      int handedBytes = 0,
      int yours = 0,
    }) => ResetImpact(
      smartOn: smartOn,
      handed: handed,
      unfinished: unfinished,
      handedBytes: handedBytes,
      usage: BudgetUsage(
        yours: yours,
        automatic: handedBytes,
        budget: 50 * _gb,
      ),
    );

    test('says only what changes when nothing is downloaded', () {
      final message = resetMessage(impact(smartOn: false));
      expect(message, contains('50 GB space for downloads'));
      expect(message, contains('VPN interface and proxy'));
      expect(message, isNot(contains('Smart downloads')));
      expect(resetMessage(impact()), endsWith('Smart downloads turn off.'));
    });

    test('says smart downloads become the viewer\'s', () {
      final message = resetMessage(
        impact(handed: 3, unfinished: 1, handedBytes: 6 * _gb),
      );
      expect(message, contains('The 3 downloads they made (6.0 GB)'));
      expect(message, contains('The unfinished one keeps downloading.'));
      expect(message, isNot(contains('more than the')));
    });

    test('warns when the viewer\'s downloads then fill the budget', () {
      expect(
        resetMessage(impact(handed: 1, handedBytes: 6 * _gb, yours: 46 * _gb)),
        contains('more than the 50 GB space for downloads'),
      );
      expect(
        resetMessage(impact(handed: 1, handedBytes: 6 * _gb, yours: 40 * _gb)),
        contains('That leaves 4.0 GB of the 50 GB'),
      );
    });
  });
}
