import 'dart:math';

import 'package:logging/logging.dart';

import 'models.dart';
import 'tracker_scrape.dart';
import 'trackers.dart';

final _log = Logger('sentorr.torrents.seeders');

typedef SeederScrape = Future<Map<String, int>> Function(
  Uri tracker,
  List<String> hashes,
);

/// Replaces seeder counts a source cannot vouch for, see [SeederCount], with
/// live ones from public trackers. Trusted counts cost no requests, and any
/// failure leaves the source's own number.
class SeederCheck {
  SeederCheck({
    SeederScrape? scrape,
    List<Uri>? trackers,
    this.allowed = _always,
    this.now = DateTime.now,
  }) : scrape = scrape ?? scrapeSeeders,
       trackers =
           trackers ?? defaultTorrentTrackers.take(2).map(Uri.parse).toList();

  final SeederScrape scrape;

  /// Asked together; the highest count wins, since each sees only the peers
  /// that announced to it and adding them would count peers twice.
  final List<Uri> trackers;

  /// False while torrent traffic is routed through a proxy or a chosen
  /// device: these requests would go around it.
  final bool Function() allowed;
  final DateTime Function() now;

  static const keepFor = Duration(minutes: 10);
  static const retryAfter = Duration(minutes: 2);

  final _known = <String, ({int seeders, DateTime at})>{};
  final _resting = <Uri, DateTime>{};

  static bool _always() => true;

  Future<List<TorrentRelease>> verify(List<TorrentRelease> releases) async {
    final doubtful =
        releases.where((r) => r.seederCount != SeederCount.exact).toList()
          ..sort((a, b) => b.seeders.compareTo(a.seeders));
    if (doubtful.isEmpty) return releases;
    if (!allowed()) {
      _log.info(
        'Kept ${doubtful.length} unverified seeder counts: '
        'torrent traffic uses a proxy or a chosen network device',
      );
      return releases;
    }
    final time = now();
    _known.removeWhere((_, seen) => time.difference(seen.at) >= keepFor);
    final hashes = {
      for (final release in doubtful)
        if (!_known.containsKey(release.infoHash)) release.infoHash,
    }.take(maxScrapeHashes).toList();
    if (hashes.isNotEmpty) await _ask(hashes, time);
    return [for (final release in releases) _checked(release)];
  }

  Future<void> _ask(List<String> hashes, DateTime time) async {
    _resting.removeWhere((_, until) => !time.isBefore(until));
    final answers = await Future.wait([
      for (final tracker in trackers)
        if (!_resting.containsKey(tracker)) _scrape(tracker, hashes),
    ]);
    for (final answer in answers) {
      for (final MapEntry(key: hash, value: seeders) in answer.entries) {
        _known[hash] = (
          seeders: max(seeders, _known[hash]?.seeders ?? 0),
          at: time,
        );
      }
    }
    _log.info(
      'Checked seeders of ${hashes.length} torrents: '
      '${hashes.where(_known.containsKey).length} answered',
    );
  }

  Future<Map<String, int>> _scrape(Uri tracker, List<String> hashes) async {
    try {
      return await scrape(tracker, hashes);
    } on Object catch (error) {
      _resting[tracker] = now().add(retryAfter);
      _log.info('Seeder check failed at ${tracker.host}: $error');
      return const {};
    }
  }

  TorrentRelease _checked(TorrentRelease release) {
    final live = _known[release.infoHash]?.seeders;
    return switch (release.seederCount) {
      SeederCount.capped when live != null && live > release.seeders =>
        release.withSeeders(live),
      // Trackers miss peers found elsewhere, so zero ranks last rather than
      // ruling the torrent out.
      SeederCount.untrusted when live != null => release.withSeeders(
        max(1, live),
      ),
      _ => release,
    };
  }
}
