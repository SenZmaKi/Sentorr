import 'dart:io';

import 'package:test/test.dart';
import 'package:torrent_stream/src/engine/stream_files.dart';

void main() {
  late Directory root;
  setUp(
    () async => root = await Directory.systemTemp.createTemp('stream-files-'),
  );
  tearDown(() => root.delete(recursive: true));

  test(
    'restart cleanup deletes only streamed siblings and invalidates resume first',
    () async {
      final journal = StreamFiles(() => root.path, 'fixture');
      final saved = await File(
        '${root.path}/episode5.mkv',
      ).writeAsString('saved');
      await journal.record(6, 'pack/episode6.mkv');
      final stream = await File(
        '${root.path}/pack/episode6.mkv',
      ).create(recursive: true);
      await stream.writeAsString('streamed');
      final unrelated = await File(
        '${root.path}/notes.txt',
      ).writeAsString('keep');
      var invalidated = false;
      // Reconstruct from disk, as after a crash/restart.
      await StreamFiles(() => root.path, 'fixture').clean(
        invalidate: () async {
          expect(await stream.exists(), isTrue);
          invalidated = true;
        },
      );
      expect(invalidated, isTrue);
      expect(await stream.exists(), isFalse);
      expect(await stream.parent.exists(), isFalse);
      expect(await saved.readAsString(), 'saved');
      expect(await unrelated.exists(), isTrue);
    },
  );

  test(
    'saving a streamed episode transfers ownership before cleanup',
    () async {
      final journal = StreamFiles(() => root.path, 'fixture');
      await journal.record(5, 'episode5.mkv');
      final saved = await File(
        '${root.path}/episode5.mkv',
      ).writeAsString('saved');
      await journal.keep({5});
      await journal.record(5, 'episode5.mkv');
      await journal.clean(
        invalidate: () async => fail('No stream files remain'),
      );
      expect(await saved.exists(), isTrue);
    },
  );

  test(
    'promotion journals existing streamed files but preserves selected downloads',
    () async {
      final journal = StreamFiles(() => root.path, 'fixture');
      final saved = await File(
        '${root.path}/episode5.mkv',
      ).writeAsString('saved');
      final stream = await File(
        '${root.path}/episode6.mkv',
      ).writeAsString('streamed');
      await journal.record(5, 'episode5.mkv', moved: true);
      await journal.record(6, 'episode6.mkv', moved: true);
      await journal.keep({5});
      await journal.clean(invalidate: () async {});
      expect(await saved.exists(), isTrue);
      expect(await stream.exists(), isFalse);
    },
  );

  test('failed invalidation preserves stream files for retry', () async {
    final journal = StreamFiles(() => root.path, 'fixture');
    await journal.record(6, 'episode6.mkv');
    final stream = await File(
      '${root.path}/episode6.mkv',
    ).writeAsString('streamed');
    await expectLater(
      journal.clean(invalidate: () async => throw StateError('busy')),
      throwsStateError,
    );
    expect(await stream.exists(), isTrue);
    await journal.clean(invalidate: () async {});
    expect(await stream.exists(), isFalse);
  });

  test('never journals paths outside torrent storage', () async {
    final journal = StreamFiles(() => root.path, 'fixture');
    await expectLater(journal.record(0, '../outside'), throwsArgumentError);
    await expectLater(journal.record(0, '/outside'), throwsArgumentError);
  });
}
