import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/torrents/metadata_files.dart';

Uint8List _bytes(String s) => Uint8List.fromList(utf8.encode(s));

void main() {
  test('files keep their torrent order, folder and padding', () {
    final files = filesInMetadata(
      _bytes(
        'd4:infod5:filesl'
        'd6:lengthi100e4:pathl9:Movie.mkvee'
        'd4:attr1:p6:lengthi5e4:pathl4:.pad1:5ee'
        'd6:lengthi7e4:pathl4:Subs6:en.srtee'
        'e4:name5:Movieee',
      ),
    );
    expect(files.map((f) => (f.index, f.path, f.length, f.isPadFile)), [
      (0, 'Movie/Movie.mkv', 100, false),
      (1, 'Movie/.pad/5', 5, true),
      (2, 'Movie/Subs/en.srt', 7, false),
    ]);
  });

  test('a single file is the torrent itself', () {
    final files = filesInMetadata(
      _bytes('d4:infod6:lengthi100e4:name9:Movie.mkvee'),
    );
    expect(files.single.path, 'Movie.mkv');
  });

  test('anything else is refused', () {
    for (final bad in [
      '',
      'd4:info',
      'i5e',
      '9:short',
      'd4:infod4:name99:xee',
    ]) {
      expect(() => filesInMetadata(_bytes(bad)), throwsFormatException);
    }
  });
}
