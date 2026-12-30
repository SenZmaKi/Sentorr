import 'package:sentorr/torrents/models.dart';
import 'package:sentorr/torrents/parsing.dart';
import 'package:sentorr/torrents/seeder_check.dart';
import 'package:test/test.dart';

TorrentRelease _release(int id, int seeders, SeederCount count) {
  final hash = id.toRadixString(16).padLeft(40, '0');
  return TorrentRelease(
    source: TorrentSourceId.yts,
    name: 'Film',
    infoHash: hash,
    magnet: magnetFor(hash, 'Film'),
    seeders: seeders,
    sizeBytes: 1,
    seederCount: count,
  );
}

void main() {
  final a = Uri.parse('udp://a:1'), b = Uri.parse('udp://b:1');
  final capped = _release(1, 100, SeederCount.capped);
  final wrong = _release(2, 5000, SeederCount.untrusted);
  final exact = _release(3, 40, SeederCount.exact);
  var time = DateTime(2026);
  late List<(Uri, List<String>)> asked;
  late Map<Uri, Map<String, int>?> answers;
  setUp(() {
    time = DateTime(2026);
    asked = [];
    answers = {a: {}, b: {}};
  });
  SeederCheck check({bool allowed = true}) => SeederCheck(
    trackers: [a, b],
    allowed: () => allowed,
    now: () => time,
    scrape: (tracker, hashes) async {
      asked.add((tracker, hashes));
      return answers[tracker] ?? (throw StateError('down'));
    },
  );

  test('only doubtful counts are looked up, keeping the highest', () async {
    answers = {
      a: {capped.infoHash: 700, wrong.infoHash: 3},
      b: {capped.infoHash: 743, wrong.infoHash: 9},
    };
    final result = await check().verify([capped, wrong, exact]);
    expect(result.map((r) => r.seeders), [743, 9, 40]);
    expect(result.map((r) => r.seederCount).toSet(), {SeederCount.exact});
    expect(asked, hasLength(2));
    expect(asked.first.$2, isNot(contains(exact.infoHash)));
  });

  test('trusted counts cost no requests', () async {
    await check().verify([exact]);
    expect(asked, isEmpty);
  });

  test('a cap is never lowered and zero never rules a torrent out', () async {
    answers = {
      a: {capped.infoHash: 60, wrong.infoHash: 0},
      b: {},
    };
    final result = await check().verify([capped, wrong]);
    expect(result.first.seeders, 100);
    expect(result.first.seederCount, SeederCount.capped);
    expect(result.last.seeders, 1);
  });

  test('answers are remembered and failing trackers rest', () async {
    answers = {
      a: {capped.infoHash: 743},
      b: null,
    };
    final subject = check();
    await subject.verify([capped]);
    expect((await subject.verify([capped])).single.seeders, 743);
    expect(asked, hasLength(2));
    await subject.verify([wrong]);
    expect(asked.last.$1, a);
    expect(asked, hasLength(3));
    time = time.add(SeederCheck.keepFor);
    await subject.verify([capped]);
    expect(asked, hasLength(5));
  });

  test('nothing is asked around a proxy', () async {
    expect((await check(allowed: false).verify([capped])).single, capped);
    expect(asked, isEmpty);
  });
}
