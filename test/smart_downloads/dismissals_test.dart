import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/backup/backup_bundle.dart';
import 'package:sentorr/backup/watch_backup.dart';
import 'package:sentorr/following/snapshot.dart';
import 'package:sentorr/shared/persistence/json_file_store.dart';
import 'package:sentorr/smart_downloads/dismissals.dart';
import 'package:sentorr/sync/payload.dart';

void main() {
  late Directory root;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('sentorr-dismissals-');
  });
  tearDown(() => root.delete(recursive: true));

  JsonFileStore store() => JsonFileStore(File('${root.path}/smart.json'));

  test('a dismissal during the first load is kept', () async {
    final dismissals = SmartDismissals(store);
    final loading = dismissals.load();
    await dismissals.add('tt1');
    expect(await loading, {'tt1'});
    expect(await dismissals.load(), {'tt1'});
    await dismissals.add('tt2');
    expect(await SmartDismissals(store).load(), {'tt1', 'tt2'});
  });

  test('only the most recent dismissals are remembered', () async {
    final dismissals = SmartDismissals(store);
    for (var n = 0; n <= SmartDismissals.capacity; n++) {
      await dismissals.add('tt$n');
    }
    final ids = await SmartDismissals(store).load();
    expect(ids, hasLength(SmartDismissals.capacity));
    expect(ids, isNot(contains('tt0')));
    expect(ids.last, 'tt${SmartDismissals.capacity}');
  });

  test('a list saved before dismissals synced still loads in order', () async {
    await store().write({
      'version': 1,
      'dismissed': ['tt3', 'tt1', 'junk'],
    });
    expect(await SmartDismissals(store).load(), {'tt3', 'tt1'});
  });

  test('another device\'s dismissals join this one\'s and are saved', () async {
    var changes = 0;
    final dismissals = SmartDismissals(store, onChanged: () => changes++);
    await dismissals.add('tt1');
    final elsewhere = DismissalsSnapshot({
      'tt1': DateTime.utc(2020),
      'tt2': DateTime.utc(2021),
    });
    await dismissals.merge(elsewhere);
    expect(changes, 2);
    // Nothing new: no save, so no sync or backup is set off.
    await dismissals.merge(elsewhere);
    expect(changes, 2);
    expect(await SmartDismissals(store).load(), {'tt2', 'tt1'});
  });

  test('the newest dismissals win a merge past capacity', () {
    DismissalsSnapshot from(int start) => DismissalsSnapshot({
      for (var n = start; n < start + DismissalsSnapshot.capacity; n++)
        'tt$n': DateTime.utc(2026).add(Duration(minutes: n)),
    });
    final merged = from(0).merge(from(100));
    expect(merged.at, hasLength(DismissalsSnapshot.capacity));
    expect(merged.at.keys.first, 'tt100');
  });

  test('dismissals travel in sync payloads and backups', () {
    final dismissals = DismissalsSnapshot({'tt7': DateTime.utc(2026)});
    const watch = WatchSnapshot([], {});
    const following = FollowedSnapshot([], {});
    final payload = SyncPayload.fromJson(
      SyncPayload(
        watch: watch,
        following: following,
        dismissals: dismissals,
      ).toJson(),
    );
    expect(payload.dismissals.matches(dismissals), isTrue);
    final bundle = BackupBundle.decode(
      BackupBundle(
        watch: watch,
        following: following,
        dismissals: dismissals,
      ).encode(),
    );
    expect(bundle.dismissals.matches(dismissals), isTrue);
    expect(
      bundle.matches(BackupBundle(watch: watch, following: following)),
      isFalse,
    );
  });
}
