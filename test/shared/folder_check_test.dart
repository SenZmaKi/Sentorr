import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/shared/folder_check.dart';

void main() {
  late Directory root;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('sentorr-folder-');
  });
  tearDown(() => root.delete(recursive: true));

  test('a writable folder passes and is left as it was', () async {
    expect(await canSaveIn(root.path), isTrue);
    expect(root.listSync(), isEmpty);
  });

  test('a path that cannot hold files is refused', () async {
    final file = File('${root.path}/file')..writeAsStringSync('x');
    expect(await canSaveIn(file.path), isFalse);
  });

  test('a read-only folder is refused', () async {
    final folder = Directory('${root.path}/locked')..createSync();
    Process.runSync('chmod', ['500', folder.path]);
    addTearDown(() => Process.runSync('chmod', ['700', folder.path]));
    expect(await canSaveIn(folder.path), isFalse);
  }, skip: Platform.isWindows);
}
