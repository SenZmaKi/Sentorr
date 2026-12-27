import 'dart:io';

import 'package:sentorr/imdb/models.dart';
import 'package:sentorr/imdb/repository.dart';
import 'package:sentorr/shared/net/net.dart';
import 'package:sentorr/torrents/anime/adapter.dart';
import 'package:sentorr/torrents/models.dart';
import 'package:sentorr/torrents/sources/nyaa.dart';

/// Read-only live experiment: metadata and search results, no torrent transfer.
Future<void> main(List<String> args) async {
  final id = args.isNotEmpty ? args[0] : 'tt0388629';
  final number = args.length > 1 ? int.parse(args[1]) : 1122;
  final season = args.length > 2 ? int.parse(args[2]) : 1;
  if (!animeProfiles.containsKey(id) || number < 1 || season < 1) {
    throw ArgumentError('Use a supported IMDb series ID and positive episode.');
  }
  final network = NetworkClient();
  try {
    final imdb = ImdbRepository(network.dio);
    final details = await imdb.getTitleDetails(id, previewLimit: 1);
    stdout.writeln('${details.title.title}: IMDb seasons ${details.seasons}');
    String? cursor;
    ImdbEpisode? selected;
    final seen = <String>{};
    do {
      final page = await imdb.getEpisodes(
        id,
        season,
        limit: 50,
        cursor: cursor,
      );
      selected = page.items.where((e) => e.episodeNumber == number).firstOrNull;
      cursor = page.nextCursor;
      if (cursor != null && !seen.add(cursor)) {
        throw StateError('IMDb repeated a cursor');
      }
    } while (selected == null && cursor != null);
    if (selected == null) throw StateError('Episode $number not found');
    final query = TorrentQuery(
      title: details.title.title,
      imdbId: id,
      episodeImdbId: selected.title.id,
      season: selected.seasonNumber,
      episode: selected.episodeNumber,
      genres: details.title.genres.toSet(),
    );
    final adapter = AnimeTorrentAdapter(imdb);
    final adapted = await adapter.adapt(query);
    if (adapted == null) throw StateError('Adapter refused this episode');
    stdout.writeln('${selected.title.id}: ${selected.title.title}');
    stdout.writeln('${query.searchText}: ${adapted.searchTexts.join(" / ")}');
    final releases = await NyaaSource(
      network.dio,
      animeAdapter: adapter,
    ).search(query);
    stdout.writeln('${releases.length} accepted Nyaa releases');
    for (final release in releases.take(8)) {
      stdout.writeln('${release.seeders} seeders: ${release.name}');
    }
    if (releases.isEmpty) exitCode = 2;
  } catch (error) {
    stderr.writeln('Anime adapter live check failed: $error');
    exitCode = 1;
  } finally {
    await network.close();
  }
}
