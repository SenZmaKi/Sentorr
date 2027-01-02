import 'package:sentorr/torrents/models.dart';
import 'package:sentorr/torrents/parsing.dart';

TorrentRelease release(
  int id, {
  int? resolution = 1080,
  int seeders = 50,
  int size = 1000000000,
  bool pack = false,
  String name = 'Example Movie 2020',
}) {
  final hash = id.toRadixString(16).padLeft(40, '0');
  return TorrentRelease(
    source: TorrentSourceId.pirateBay,
    name: name,
    infoHash: hash,
    magnet: magnetFor(hash, 'Example Movie'),
    seeders: seeders,
    sizeBytes: size,
    resolution: resolution,
    isSeasonPack: pack,
  );
}
