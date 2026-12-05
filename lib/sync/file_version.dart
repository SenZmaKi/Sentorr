import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import '../library/models.dart';

/// A file served to paired devices and the version its offers name, read
/// from the file's current stat.
typedef SharedFile = ({File file, String Function(FileStat stat) version});

/// Identifies a served file incarnation; replacing or modifying it invalidates
/// offers and partial copies, even when the replacement has the same size.
String fileVersion(File file) {
  return fileVersionFromStat(file, file.statSync());
}

String fileVersionFromStat(File file, FileStat stat) {
  return _hash(
    '${file.absolute.path}:${stat.size}:${stat.modified.microsecondsSinceEpoch}:${stat.changed.microsecondsSinceEpoch}',
  );
}

/// Identifies a finished download by what it holds rather than its
/// timestamps: a torrent still seeding it keeps touching those, which would
/// refuse every offer. Another download in its place is another entry.
String downloadFileVersion(LibraryEntry entry, int size) => _hash(
  '${File(entry.path).absolute.path}:$size:'
  '${entry.release.infoHash.toLowerCase()}:${entry.fileIndex}:'
  '${entry.downloadId}:${entry.addedAt.microsecondsSinceEpoch}',
);

String _hash(String identity) =>
    sha256.convert(utf8.encode(identity)).toString();
