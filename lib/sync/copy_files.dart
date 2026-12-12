import 'dart:async';
import 'dart:io';

import 'client.dart';

/// Appends [body] to [partial] from byte [have], writing each chunk before
/// reading the next so a slow or full disk stops the transfer at once.
/// Never writes past [size]; fails when nothing arrives for [stall].
/// Returns how many bytes the file then holds.
Future<int> writeCopyBody(
  Stream<List<int>> body,
  File partial, {
  required int have,
  required int size,
  required Duration stall,
  required bool Function() wanted,
  required void Function(int have) progress,
}) async {
  final file = await partial.open(
    mode: have > 0 ? FileMode.append : FileMode.write,
  );
  try {
    await for (final chunk in body.timeout(stall)) {
      if (!wanted()) break;
      if (have + chunk.length > size) {
        throw const PeerException('The source sent more than the file holds');
      }
      await file.writeFrom(chunk);
      have += chunk.length;
      progress(have);
    }
  } finally {
    await file.close();
  }
  return have;
}

/// Drops a response whose body is not wanted without waiting for it.
Future<void> discardBody(HttpClientResponse response) =>
    response.listen(null).cancel();

/// Moves [partial] to [path], replacing any file there. Windows will not
/// rename over a file, so the old one is set aside first and put back if
/// the move still fails.
Future<void> publishCopy(File partial, String path) async {
  try {
    await partial.rename(path);
    return;
  } on FileSystemException {
    if (!await File(path).exists()) rethrow;
  }
  final aside = File('$path.replaced');
  if (await aside.exists()) await aside.delete();
  await File(path).rename(aside.path);
  try {
    await partial.rename(path);
  } catch (_) {
    await aside.rename(path);
    rethrow;
  }
  await aside.delete();
}
