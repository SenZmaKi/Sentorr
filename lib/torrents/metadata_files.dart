import 'dart:convert';
import 'dart:typed_data';

import 'package:torrent_stream/torrent_stream.dart';

/// The files [torrent] lists, as the engine would once it is added: indexed
/// in torrent order, under the torrent's own folder when it has several.
/// Read without the engine, so nothing is contacted. Empty when it lists
/// them some other way, as v2-only torrents do; throws [FormatException]
/// when it is not a torrent.
List<TorrentStreamFile> filesInMetadata(Uint8List torrent) {
  final root = _Reader(torrent).value(0);
  final info = root is Map<String, Object?> ? root['info'] : null;
  if (info is! Map<String, Object?>) {
    throw const FormatException('No info dictionary');
  }
  final name = _text(info, 'name');
  final listed = info['files'];
  if (listed is! List<Object?>) {
    final length = info['length'];
    return [
      if (length is int)
        TorrentStreamFile(
          index: 0,
          path: name,
          length: length,
          isPadFile: false,
        ),
    ];
  }
  return [
    for (final (index, file) in listed.indexed)
      if (file is Map<String, Object?>)
        TorrentStreamFile(
          index: index,
          path: [name, ..._path(file)].join('/'),
          length: switch (file['length']) {
            final int length => length,
            _ => 0,
          },
          isPadFile: _text(file, 'attr').contains('p'),
        ),
  ];
}

String _text(Map<String, Object?> from, String key) =>
    switch (from['$key.utf-8'] ?? from[key]) {
      final Uint8List bytes => utf8.decode(bytes, allowMalformed: true),
      _ => '',
    };

Iterable<String> _path(Map<String, Object?> file) =>
    switch (file['path.utf-8'] ?? file['path']) {
      final List<Object?> parts => parts.whereType<Uint8List>().map(
        (part) => utf8.decode(part, allowMalformed: true),
      ),
      _ => const [],
    };

/// Decodes bencode, leaving strings as bytes: piece hashes are not text.
class _Reader {
  _Reader(this.bytes);
  final Uint8List bytes;
  int _at = 0;

  int get _byte => _at < bytes.length
      ? bytes[_at]
      : throw const FormatException('Truncated bencode');

  Object? value(int depth) {
    if (depth > 64) throw const FormatException('Bencode nesting limit');
    switch (_byte) {
      case 0x64: // d
        _at++;
        final map = <String, Object?>{};
        while (_byte != 0x65) {
          final key = latin1.decode(_string());
          map[key] = value(depth + 1);
        }
        _at++;
        return map;
      case 0x6C: // l
        _at++;
        final list = <Object?>[];
        while (_byte != 0x65) {
          list.add(value(depth + 1));
        }
        _at++;
        return list;
      case 0x69: // i
        _at++;
        return _number(0x65);
      default:
        return _string();
    }
  }

  int _number(int end) {
    final start = _at;
    while (_byte != end) {
      _at++;
    }
    final number = int.tryParse(latin1.decode(bytes.sublist(start, _at++)));
    return number ?? (throw const FormatException('Invalid bencode number'));
  }

  Uint8List _string() {
    final length = _number(0x3A);
    if (length < 0 || length > bytes.length - _at) {
      throw const FormatException('Truncated bencode string');
    }
    return Uint8List.sublistView(bytes, _at, _at += length);
  }
}
