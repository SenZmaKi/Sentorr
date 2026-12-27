import 'package:dio/dio.dart';

import '../../imdb/models.dart';
import '../../imdb/repository.dart';

class AnimeNumbering {
  const AnimeNumbering(this.offset, this.lastEpisode);
  final int offset, lastEpisode;
}

sealed class AnimeNumberingStrategy {
  const AnimeNumberingStrategy();
  Future<AnimeNumbering> resolve(
    ImdbRepository imdb,
    ImdbTitleDetails details,
    int season,
    int episode,
    CancelToken? cancel,
  );
}

/// Equivalence for a verified single-season catalog entry, regardless of
/// whether the anime is ongoing, finished, or normally marketed as a season.
class DirectNumbering extends AnimeNumberingStrategy {
  const DirectNumbering();
  @override
  Future<AnimeNumbering> resolve(
    ImdbRepository imdb,
    ImdbTitleDetails details,
    int season,
    int episode,
    CancelToken? cancel,
  ) async {
    final regular = details.seasons.where((s) => s > 0).toList();
    if (season != 1 || regular.length != 1 || regular.single != 1) {
      throw const FormatException('Direct numbering needs one regular season');
    }
    return const AnimeNumbering(0, 9999);
  }
}

/// Reviewed spans. Earlier seasons must still contain exactly these positive
/// episode numbers. Episode zero is checked separately and never shifts offsets.
class MappedNumbering extends AnimeNumberingStrategy {
  const MappedNumbering(this.seasonLengths);
  final Map<int, int> seasonLengths;

  @override
  Future<AnimeNumbering> resolve(
    ImdbRepository imdb,
    ImdbTitleDetails details,
    int season,
    int episode,
    CancelToken? cancel,
  ) async {
    final length = seasonLengths[season];
    if (length == null ||
        episode > length ||
        !details.seasons.contains(season)) {
      throw const FormatException('Episode is outside the reviewed mapping');
    }
    var offset = 0;
    for (var previous = 1; previous < season; previous++) {
      final expected = seasonLengths[previous];
      if (expected == null || !details.seasons.contains(previous)) {
        throw const FormatException('Missing preceding season');
      }
      final numbers = <int>{}, ids = <String>{}, cursors = <String>{};
      String? cursor;
      do {
        final page = await imdb.getEpisodes(
          details.title.id,
          previous,
          limit: 50,
          cursor: cursor,
          cancelToken: cancel,
        );
        for (final entry in page.items) {
          final number = entry.episodeNumber;
          if (entry.seasonNumber != previous ||
              number == null ||
              number < 0 ||
              !ids.add(entry.title.id)) {
            throw const FormatException('Ambiguous IMDb episode collection');
          }
          if (number == 0) continue;
          if (number > expected || !numbers.add(number)) {
            throw const FormatException('IMDb numbering changed');
          }
        }
        cursor = page.nextCursor;
        if (cursor != null && (!cursors.add(cursor) || cursors.length > 200)) {
          throw const FormatException(
            'IMDb repeated or exceeded episode pages',
          );
        }
      } while (cursor != null);
      if (numbers.length != expected) {
        throw const FormatException('Incomplete preceding season');
      }
      offset += expected;
    }
    return AnimeNumbering(offset, length);
  }
}
