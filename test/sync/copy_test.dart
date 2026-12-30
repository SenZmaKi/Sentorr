import 'dart:io';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sentorr/downloads/background_hold.dart';
import 'package:sentorr/downloads/download_detail.dart';
import 'package:sentorr/imdb/models.dart';
import 'package:sentorr/library/layout.dart';
import 'package:sentorr/library/models.dart';
import 'package:sentorr/library/notifier.dart';
import 'package:sentorr/player/models.dart';
import 'package:sentorr/player/stream/offline_source.dart';
import 'package:sentorr/sync/copies.dart';
import 'package:sentorr/sync/peer_source.dart';
import 'package:sentorr/sync/peer_subtitles.dart';
import 'package:sentorr/sync/peers.dart';
import 'package:sentorr/sync/service.dart';
import 'package:sentorr/torrents/models.dart';

import '../support/fake_imdb.dart';
import 'harness.dart';

final _series = fakeTitle(2, series: true);
final _release = TorrentRelease(
  source: TorrentSourceId.values.first,
  name: 'Show S01',
  infoHash: 'b' * 40,
  magnet: Uri.parse('magnet:?xt=urn:btih:${'b' * 40}'),
  seeders: 10,
  sizeBytes: 1000,
  isSeasonPack: true,
);

PlaybackItem _episode(int n) => PlaybackItem(
  title: ImdbTitle(id: 'tt10$n', title: 'Episode $n'),
  series: _series,
  season: 1,
  episode: n,
);

List<int> _bytes(int n) => List.generate(200000 + n, (i) => (i * n) % 253);

class _Hold extends Notifier<BackgroundHold?> {
  _Hold([this.first]);
  final BackgroundHold? first;

  @override
  BackgroundHold? build() => first;

  void set(BackgroundHold? hold) => state = hold;
}

final _holdProvider = NotifierProvider<_Hold, BackgroundHold?>(_Hold.new);

void main() {
  late Directory temp;
  setUp(() async {
    temp = await Directory.systemTemp.createTemp('sentorr_copy');
    addTearDown(() => temp.delete(recursive: true));
  });

  /// A laptop sharing episodes 1 and 2, paired with a phone that has none.
  Future<(ProviderContainer, ProviderContainer)> devices({
    BackgroundHold? hold,
  }) async {
    final shared = [
      for (final n in [1, 2])
        () {
          final file = File(p.join(temp.path, 'laptop', 'E$n.mkv'))
            ..createSync(recursive: true)
            ..writeAsBytesSync(_bytes(n));
          return LibraryEntry(
            item: _episode(n),
            downloadId: 'd$n',
            release: _release,
            fileIndex: n,
            path: file.path,
            addedAt: DateTime(2026),
          );
        }(),
    ];
    final laptop = await syncDevice('Laptop', library: shared);
    final phone = await syncDevice(
      'Phone',
      overrides: [
        downloadsDirectoryProvider.overrideWithValue(
          p.join(temp.path, 'phone'),
        ),
        _holdProvider.overrideWith(() => _Hold(hold)),
        backgroundHoldProvider.overrideWith((ref) => ref.watch(_holdProvider)),
      ],
    );
    await pair(laptop, phone);
    await phone.read(peersProvider.notifier).syncWith(idOf(laptop));
    return (laptop, phone);
  }

  test('sends the subtitles beside a download to a paired device', () async {
    final (laptop, phone) = await devices();
    File(p.join(temp.path, 'laptop', 'E1.fr.srt')).writeAsBytesSync([0xe9, 10]);
    File(p.join(temp.path, 'laptop', 'Other.srt')).writeAsBytesSync([1]);
    final source =
        phone.read(
              Provider(
                (ref) =>
                    sharedPeerSource(ref, ref.read(peersProvider), _episode(1)),
              ),
            )!
            as PeerFile;
    final subtitles = await source.subtitles!();
    expect(subtitles.map((s) => s.label), ['fr']);
    expect(subtitles.single.bytes, [0xe9, 10], reason: 'not re-encoded');

    final service = phone.read(syncServiceProvider);
    expect(await fetchPeerSubtitles(service, idOf(laptop), 'tt102'), isEmpty);
    expect(await fetchPeerSubtitles(service, idOf(laptop), 'tt999'), isEmpty);
  });

  test(
    'copies a season\'s episodes a paired device has, resuming one',
    () async {
      final (_, phone) = await devices();
      final copies = phone.read(peerCopiesProvider);
      final offer = copies.offer((i) => i.series?.id == _series.id);
      expect(offer.ids, {'tt101', 'tt102'});
      expect(offer.devices, 'Laptop');

      // Episode 2 was half copied before.
      final second = layoutFor(
        _episode(2),
        p.join(temp.path, 'phone'),
        'E2.mkv',
      );
      final target = p.join(second.directory, second.name);
      File('$target.part')
        ..createSync(recursive: true)
        ..writeAsBytesSync(_bytes(2).sublist(0, 50000));

      final media = offer.copies.firstWhere((c) => c.media.id == 'tt102');
      File('$target.part.json').writeAsStringSync(
        jsonEncode([
          media.deviceId,
          media.media.version,
          media.media.size,
          media.media.release.infoHash,
          media.media.fileIndex,
        ]),
      );
      copies.start(offer);
      expect(
        phone.read(offlineStateProvider('tt101')),
        isA<Downloading>().having((s) => s.from, 'from', 'Laptop'),
      );
      // Offered once: what is copying is not offered again.
      expect(copies.offer((i) => i.series?.id == _series.id).isEmpty, true);

      await until(() => phone.read(libraryProvider).length == 2);
      for (final n in [1, 2]) {
        final entry = phone.read(libraryProvider.notifier).entry('tt10$n')!;
        expect(File(entry.path).readAsBytesSync(), _bytes(n));
        expect(entry.downloadId, startsWith('copy:'));
        expect(entry.release.infoHash, _release.infoHash);
        expect(entry.fileIndex, n);
        expect(phone.read(offlineStateProvider('tt10$n')), isA<Downloaded>());
      }
      expect(
        File(target).path,
        endsWith(p.join('Season 01', 'Title 2 S01E02.mkv')),
      );
      expect(File('$target.part').existsSync(), false);
      expect(phone.read(copyingProvider), isEmpty);
    },
  );

  test(
    'a partial from another source is restarted instead of spliced',
    () async {
      final (_, phone) = await devices();
      final copies = phone.read(peerCopiesProvider);
      final layout = layoutFor(
        _episode(1),
        p.join(temp.path, 'phone'),
        'E1.mkv',
      );
      final target = p.join(layout.directory, layout.name);
      File('$target.part')
        ..createSync(recursive: true)
        ..writeAsBytesSync(List.filled(50000, 255));
      File('$target.part.json')
          .writeAsStringSync('["old-source","old-version"]');
      copies.start(copies.offer((i) => i.id == 'tt101'));
      await until(() => phone.read(libraryProvider).length == 1);
      expect(File(target).readAsBytesSync(), _bytes(1));
      expect(File('$target.part.json').existsSync(), false);
    },
  );

  test(
    'a replaced download invalidates the advertised copy before transfer',
    () async {
      final (laptop, phone) = await devices();
      final copies = phone.read(peerCopiesProvider);
      final offer = copies.offer((i) => i.id == 'tt101');
      final library = laptop.read(libraryProvider.notifier);
      final entry = library.entry('tt101')!;
      File(entry.path).writeAsBytesSync(List.filled(_bytes(1).length, 255));
      await library.update(
        LibraryEntry(
          item: entry.item,
          downloadId: entry.downloadId,
          release: entry.release,
          fileIndex: entry.fileIndex,
          path: entry.path,
          addedAt: entry.addedAt.add(const Duration(minutes: 1)),
        ),
      );
      copies.start(offer);
      await until(() => phone.read(copyingProvider).isEmpty);
      expect(phone.read(libraryProvider), isEmpty);
    },
  );

  test('a cancelled copy leaves nothing behind', () async {
    final (_, phone) = await devices();
    final copies = phone.read(peerCopiesProvider);
    copies.start(copies.offer((i) => i.id == 'tt101'));
    await copies.cancel('tt101');
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(phone.read(libraryProvider), isEmpty);
    expect(phone.read(copyingProvider), isEmpty);
    expect(
      Directory(p.join(temp.path, 'phone')).existsSync()
          ? Directory(p.join(temp.path, 'phone'))
                .listSync(recursive: true)
                .whereType<File>()
          : const <File>[],
      isEmpty,
    );
  });

  test('an automatic download copies without asking', () async {
    final (_, phone) = await devices();
    final copies = phone.read(peerCopiesProvider);
    expect(
      copies.copyIfOffered(_episode(1), origin: LibraryOrigin.series),
      true,
    );
    expect(
      copies.copyIfOffered(_episode(3), origin: LibraryOrigin.series),
      false,
    );
    await until(() => phone.read(libraryProvider).length == 1);
    expect(phone.read(libraryProvider).single.automatic, true);
  });

  test('a smart pick copied from a device keeps why it was picked', () async {
    final (_, phone) = await devices();
    phone
        .read(peerCopiesProvider)
        .copyIfOffered(
          _episode(1),
          origin: LibraryOrigin.smart,
          reason: 'Next episode',
        );
    await until(() => phone.read(libraryProvider).length == 1);
    final entry = phone.read(libraryProvider).single;
    expect(entry.origin, LibraryOrigin.smart);
    expect(entry.reason, 'Next episode');
  });

  /// Starts copying episode 1 as smart downloads would.
  PeerCopies startSmart(ProviderContainer phone) {
    final copies = phone.read(peerCopiesProvider);
    copies.start(
      copies.offer((i) => i.id == 'tt101'),
      origin: LibraryOrigin.smart,
      reason: 'Next episode',
    );
    return copies;
  }

  test('a smart copy kept while it runs becomes the viewer\'s', () async {
    final (_, phone) = await devices();
    final copies = startSmart(phone);
    expect(copies.promote('tt101'), isTrue);
    expect(
      phone.read(copyingProvider)['tt101']!.entry.origin,
      LibraryOrigin.manual,
    );
    await until(() => phone.read(libraryProvider).isNotEmpty);
    expect(phone.read(libraryProvider).single.origin, LibraryOrigin.manual);
  });

  test('turning smart downloads off cancels their copies only', () async {
    final (_, phone) = await devices();
    final copies = startSmart(phone);
    copies.start(copies.offer((i) => i.id == 'tt102'));
    await copies.cancelAll(LibraryOrigin.smart);
    expect(phone.read(copyingProvider).keys, ['tt102']);
    await until(() => phone.read(copyingProvider).isEmpty);
    expect(phone.read(libraryProvider).single.id, 'tt102');
  });

  test('an automatic copy waits out a hold; the viewer\'s goes on', () async {
    final (_, phone) = await devices(hold: BackgroundHold.playback);
    final copies = startSmart(phone);
    copies.start(copies.offer((i) => i.id == 'tt102'));
    await until(() => phone.read(libraryProvider).isNotEmpty);
    expect(phone.read(libraryProvider).single.id, 'tt102');
    expect(
      phone.read(copyingProvider)['tt101']!.held,
      DownloadDetail.waitsForPlayback,
    );
    phone.read(_holdProvider.notifier).set(null);
    await until(() => phone.read(libraryProvider).length == 2);
    expect(phone.read(copyingProvider), isEmpty);
  });

  test('a failed copy is listed, resumes, and can be discarded', () async {
    final (laptop, phone) = await devices();
    final copies = phone.read(peerCopiesProvider);
    final offer = copies.offer((i) => i.id == 'tt101');
    final source = File(p.join(temp.path, 'laptop', 'E1.mkv'));
    final bytes = source.readAsBytesSync();
    source.deleteSync();
    copies.start(offer);
    await until(() => phone.read(failedCopiesProvider).isNotEmpty);
    expect(phone.read(copyingProvider), isEmpty);
    expect(phone.read(failedCopiesProvider)['tt101']!.from, 'Laptop');

    source.writeAsBytesSync(bytes);
    copies.retry('tt101');
    expect(phone.read(failedCopiesProvider), isEmpty);
    expect(phone.read(copyingProvider), contains('tt101'));
    await until(() => phone.read(copyingProvider).isEmpty);

    copies.discardFailed('tt101');
    expect(phone.read(failedCopiesProvider), isEmpty);
    expect(laptop.read(libraryProvider), hasLength(2));
  });
}
