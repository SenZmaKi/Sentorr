import 'package:test/test.dart';
import 'package:torrent_stream/src/engine/swarm_revival.dart';

void main() {
  var time = Duration.zero;
  late SwarmRevival revival;
  setUp(() {
    time = Duration.zero;
    revival = SwarmRevival(clock: () => time);
  });
  bool stranded({
    bool downloading = true,
    int peers = 0,
    int connections = 0,
    int candidates = 0,
    int known = 3,
  }) => revival.stranded(
    downloading: downloading,
    peers: peers,
    connections: connections,
    candidates: candidates,
    known: known,
  );

  test('only a download with known but unusable peers is stranded', () {
    expect(stranded(downloading: false), isFalse);
    expect(stranded(connections: 1), isFalse);
    expect(stranded(candidates: 1), isFalse);
    expect(stranded(known: 0), isFalse);
    expect(stranded(), isTrue);
  });

  test('a swarm that stays gone is asked for less and less', () {
    final asked = <int>[];
    for (
      ;
      time < const Duration(minutes: 8);
      time += const Duration(seconds: 1)
    ) {
      if (stranded()) asked.add(time.inSeconds);
    }
    expect(asked, [0, 30, 90, 210, 450]);
  });

  test('connecting again resets the wait', () {
    expect(stranded(), isTrue);
    time = const Duration(seconds: 30);
    expect(stranded(), isTrue);
    expect(stranded(peers: 1), isFalse);
    time = const Duration(seconds: 90);
    expect(stranded(), isTrue);
    time = const Duration(seconds: 120);
    expect(stranded(), isTrue);
  });
}
