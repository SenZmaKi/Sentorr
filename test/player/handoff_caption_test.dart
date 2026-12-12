import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/player/continuity_presence.dart';

void main() {
  late Directory dir;
  setUp(() async => dir = await Directory.systemTemp.createTemp('caption-'));
  tearDown(() => dir.delete(recursive: true));

  test('a Latin-1 subtitle file still hands off', () async {
    final file = File('${dir.path}/movie.srt')
      ..writeAsBytesSync([...'1\nCaf'.codeUnits, 0xe9, 10]);
    expect(await readHandoffCaption(file), contains('Caf'));
  });

  test('a missing or oversized file is unavailable, not an error', () async {
    expect(await readHandoffCaption(File('${dir.path}/gone.srt')), isNull);
    final big = File('${dir.path}/big.srt')
      ..writeAsBytesSync(List.filled(512 * 1024 + 1, 65));
    expect(await readHandoffCaption(big), isNull);
  });
}
