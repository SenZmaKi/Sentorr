import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sentorr/player/stream/subtitle_store.dart';

void main() {
  late Directory root;
  late SubtitleStore store;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('sentorr-store-');
    store = SubtitleStore(Directory('${root.path}/kept'), maxFiles: 2);
  });
  tearDown(() => root.delete(recursive: true));

  Uint8List text(String value) => Uint8List.fromList(utf8.encode(value));
  Matcher problem(String words) => throwsA(
    isA<SubtitleProblem>().having((p) => p.message, 'message', contains(words)),
  );

  test('a copy outlives the original and keeps its name', () async {
    final original = File('${root.path}/Film.en.SRT');
    await original.writeAsString('words');
    final path = await store.keep('Film.en.SRT', path: original.path);
    await original.delete();
    expect(p.basename(path), 'Film.en.srt');
    expect(await File(path).readAsString(), 'words');
  });

  test('bytes do without a path, and the same file is kept once', () async {
    final first = await store.keep('a.vtt', bytes: text('one'));
    expect(await store.keep('a.vtt', bytes: text('one')), first);
    expect(await store.keep('a.vtt', bytes: text('two')), isNot(first));
  });

  test('a name cannot lead out of the store', () async {
    final path = await store.keep('../../out.srt', bytes: text('one'));
    expect(p.isWithin(store.directory.path, path), isTrue);
  });

  test('what cannot be shown says why', () async {
    await expectLater(
      store.keep('a.sup', bytes: text('x')),
      problem('supported'),
    );
    await expectLater(
      store.keep('a.srt', bytes: Uint8List(0)),
      problem('empty'),
    );
    await expectLater(store.keep('a.srt'), problem('read'));
    await expectLater(
      store.keep('a.srt', bytes: Uint8List(SubtitleStore.maxBytes + 1)),
      problem('large'),
    );
    await expectLater(
      store.keep('a.sub', bytes: Uint8List.fromList([0, 0, 1, 0xBA, 0x44])),
      problem('Picture'),
    );
    expect(
      await store.keep('a.sub', bytes: text('{0}{100}Hello')),
      endsWith('a.sub'),
    );
  });

  test('the copies loaded longest ago go first', () async {
    final paths = <String>[];
    for (final (n, name) in ['a', 'b', 'c'].indexed) {
      paths.add(await store.keep('$name.srt', bytes: text(name)));
      if (n < 2) {
        await File(paths.last)
            .setLastModified(DateTime.now().subtract(Duration(hours: 5 - n)));
      }
    }
    expect(
      [for (final path in paths) File(path).existsSync()],
      [false, true, true],
    );
    expect(File(paths.first).parent.existsSync(), isFalse);
  });
}
