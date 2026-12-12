import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/shared/persistence/json_file_store.dart';
import 'package:sentorr/smart_downloads/dismissals.dart';

void main() {
  late Directory root;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('sentorr-dismissals-');
  });
  tearDown(() => root.delete(recursive: true));

  JsonFileStore store() => JsonFileStore(File('${root.path}/smart.json'));

  test('a dismissal during the first load is kept', () async {
    final dismissals = SmartDismissals(store());
    final loading = dismissals.load();
    await dismissals.add('tt1');
    expect(await loading, {'tt1'});
    expect(await dismissals.load(), {'tt1'});
    await dismissals.add('tt2');
    expect(await SmartDismissals(store()).load(), {'tt1', 'tt2'});
  });

  test('only the most recent dismissals are remembered', () async {
    final dismissals = SmartDismissals(store());
    for (var n = 0; n <= SmartDismissals.capacity; n++) {
      await dismissals.add('tt$n');
    }
    final ids = await SmartDismissals(store()).load();
    expect(ids, hasLength(SmartDismissals.capacity));
    expect(ids, isNot(contains('tt0')));
    expect(ids.last, 'tt${SmartDismissals.capacity}');
  });
}
