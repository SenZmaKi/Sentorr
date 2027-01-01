import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/library/models.dart';
import 'package:sentorr/library/notifier.dart';
import 'package:sentorr/player/linked/linked_player.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/player/stream/offline_source.dart';
import 'package:sentorr/imdb/models.dart';
import 'package:sentorr/sync/file_version.dart';
import 'package:sentorr/sync/move/notifier.dart';
import 'package:sentorr/sync/places.dart';
import 'package:sentorr/sync/service.dart';

import '../../support/fake_torrents.dart';
import '../../support/moving_player.dart';
import '../harness.dart';
import '../link/link_harness.dart';

void main() {
  test('a film moves to the TV over the real link', () async {
    final onPhone = MovingPlayer(), onTv = MovingPlayer();
    final phone = await syncDevice('Phone', overrides: onPhone.overrides);
    final tv = await syncDevice('TV', overrides: onTv.overrides);
    onPhone.container = phone;
    onTv.container = tv;
    await pair(phone, tv);
    await until(() => linked(phone, tv));
    await settled(phone, tv);
    await until(() => linkTo(tv, phone).clockOffset != null);
    onPhone.play();
    const step = Duration(milliseconds: 20);
    final playing = Timer.periodic(step, (_) {
      onPhone.tick(step);
      onTv.tick(step);
      expect(onPhone.sounds && onTv.sounds, isFalse);
    });
    addTearDown(playing.cancel);
    await until(() => onPhone.plays);
    final move = phone.read(moveProvider.notifier);
    final place = phone
        .read(playbackPlacesProvider)
        .firstWhere((p) => p.id == idOf(tv));
    move.opened();
    await until(() => onTv.engines.isNotEmpty);
    unawaited(move.choose(place));
    move.closed(place);
    await until(() => onTv.plays && onPhone.session == null);
    expect(phone.read(linkedPlaybackProvider)!.deviceId, idOf(tv));
    // The bytes stay where they were.
    final source = onTv.session!.source! as PeerFile;
    expect(source.origin!.deviceId, idOf(phone));
    expect(onTv.position, greaterThan(const Duration(minutes: 10)));
  });

  test("a moved film's file is refused once it is another", () async {
    final host = await syncDevice('Host'), phone = await syncDevice('Phone');
    await pair(host, phone);
    final http = HttpClient();
    addTearDown(() => http.close(force: true));
    final root = await Directory.systemTemp.createTemp('moved-file-');
    addTearDown(() => root.delete(recursive: true));
    final file = await File('${root.path}/movie.mp4')
        .writeAsBytes([1, 2, 3, 4]);
    final entry = LibraryEntry(
      item: PlaybackItem(
        title: ImdbTitle(id: 'tt1', title: 'Movie'),
      ),
      downloadId: 'complete',
      release: fakeRelease(1),
      fileIndex: 2,
      path: file.path,
      addedAt: DateTime.now(),
    );
    await host.read(libraryProvider.notifier).add(entry);
    final proxy = phone.read(syncServiceProvider).proxy;
    final valid = proxy.url(
      idOf(host),
      'tt1',
      fileVersion: downloadFileVersion(entry, 4),
    )!;
    // A torrent seeding the file keeps touching its timestamps.
    await file.setLastModified(DateTime.now().add(const Duration(hours: 1)));
    final request = await http.getUrl(valid);
    request.headers.set(HttpHeaders.rangeHeader, 'bytes=1-2');
    final response = await request.close();
    expect(response.statusCode, HttpStatus.partialContent);
    expect(
      await response.fold<List<int>>([], (all, chunk) => all..addAll(chunk)),
      [2, 3],
    );
    final stale = proxy.url(idOf(host), 'tt1', fileVersion: 'old')!;
    final refused = await (await http.getUrl(stale)).close();
    expect(refused.statusCode, HttpStatus.preconditionFailed);
    await refused.drain<void>();
  });
}
