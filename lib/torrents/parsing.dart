import 'models.dart';
import 'diagnostics.dart';
import 'release_metadata.dart';
import 'batch_matching.dart';

export 'links.dart';
export 'magnet.dart';

int? integer(Object? value) => int.tryParse('$value');

int? parseSize(String text) {
  final m = RegExp(
    r'^([0-9]+(?:\.[0-9]+)?)\s*(B|[KMGT]i?B)$',
    caseSensitive: false,
  ).firstMatch(text.trim());
  if (m == null) return null;
  final unit = m[2]!.toUpperCase().replaceAll('I', '');
  final power = ['B', 'KB', 'MB', 'GB', 'TB'].indexOf(unit);
  var bytes = double.parse(m[1]!);
  for (var i = 0; i < power; i++) {
    bytes *= 1024;
  }
  return bytes.isFinite ? bytes.round() : null;
}

int? resolutionOf(String text) {
  final m = RegExp(
    r'(?:^|[^\d])(2160|1080|720|576|540|480)p\b',
    caseSensitive: false,
  ).firstMatch(text.replaceAll(RegExp(r'[._]'), ' '));
  if (m != null) return int.parse(m[1]!);
  return RegExp(r'\b(?:4k|uhd)\b', caseSensitive: false).hasMatch(text)
      ? 2160
      : null;
}

String _normalize(String value) =>
    value.toLowerCase().replaceAll(RegExp(r'[^\p{L}\p{N}]', unicode: true), '');

/// Conservative full-title comparison, without token-subset matching.
double titleSimilarity(String left, String right) {
  final a = _normalize(left), b = _normalize(right);
  if (a.isEmpty || b.isEmpty) return 0;
  var row = List.generate(b.length + 1, (i) => i);
  for (var i = 0; i < a.length; i++) {
    final next = <int>[i + 1];
    for (var j = 0; j < b.length; j++) {
      final values = [
        next[j] + 1,
        row[j + 1] + 1,
        row[j] + (a[i] == b[j] ? 0 : 1),
      ];
      next.add(values.reduce((a, b) => a < b ? a : b));
    }
    row = next;
  }
  final length = a.length > b.length ? a.length : b.length;
  return 1 - row.last / length;
}

final _season = RegExp(
  r'\b(?:(?:s(\d{1,2})|season\s*(\d{1,2}))(?:\s*(?:e|episode\s*)(\d{1,3})(?!\d))?|(\d{1,2})x(\d{1,3}))\b',
  caseSensitive: false,
);
final _marker = RegExp(
  r'\b(?:s\d{1,2}(?:e\d{1,3})?|seasons?\s*\d{1,2}|complete|entire|all\s+seasons|\d{1,2}x\d{1,3}|(?:19|20)\d{2}|2160p|1080p|720p|480p|4k|uhd|bluray|brrip|bdrip|webrip|web-dl|hdtv|x264|x265)\b',
  caseSensitive: false,
);

bool matchesRelease(
  TorrentQuery query,
  String name, {
  bool trustedIdentity = false,
}) => releaseRejection(query, name, trustedIdentity: trustedIdentity) == null;

TorrentRejection? releaseRejection(
  TorrentQuery query,
  String name, {
  bool trustedIdentity = false,
}) {
  // Brackets usually hold groups and tags, but sometimes the episode.
  final clean = name
      .replaceAllMapped(
        RegExp(r'\[([^\]]*)\]'),
        (m) => _season.hasMatch(m[1]!.replaceAll(RegExp(r'[._]'), ' '))
            ? ' ${m[1]} '
            : '',
      )
      .replaceAll(RegExp(r'[._]'), ' ')
      .trim();
  final seasons = _season.allMatches(clean).toList();
  if (query.searchSeriesPacks) {
    final rejection = seriesBatchRejection(
      clean,
      query.season!,
      title: query.title,
    );
    if (rejection != null) return rejection;
  } else if (query.isSeries) {
    final metadata = ReleaseMetadata.parse(name);
    // Multi-season/range/multi-episode releases need a richer parser; fail closed.
    if (seasons.length != 1 ||
        RegExp(
          r'\b(?:s\d+|e\d+)\s*[-–]\s*(?:s|e)?\d+|e\d+e\d+',
          caseSensitive: false,
        ).hasMatch(clean)) {
      return TorrentRejection.ambiguousEpisodes;
    }
    final s = seasons.single;
    // Reject ranges and additional episode markers even in long-form names.
    if (RegExp(
      r'^\s*(?:[-–]\s*(?:s|e|episode\s*)?\d|(?:e|episode\s*)\d|\d{1,2}x\d)',
      caseSensitive: false,
    ).hasMatch(clean.substring(s.end))) {
      return TorrentRejection.ambiguousEpisodes;
    }
    if (metadata.seasons.length > 1 || metadata.episodes.length > 1) {
      return TorrentRejection.ambiguousEpisodes;
    }
    if (metadata.seasons.singleOrNull != query.season) {
      return TorrentRejection.seasonMismatch;
    }
    final episode = metadata.episodes.singleOrNull;
    if (query.isSeasonPack ? episode != null : episode != query.episode) {
      return TorrentRejection.episodeMismatch;
    }
  } else if (seasons.isNotEmpty) {
    return TorrentRejection.seasonMismatch;
  }
  if (!query.isSeries &&
      RegExp(
            r'\b(?:collection|trilogy|quadrilogy|anthology|pack)\b|\b\d+\s*[-–]\s*\d+\b',
            caseSensitive: false,
          )
          .allMatches(clean)
          .any(
            (m) => !query.title.toLowerCase().contains(m[0]!.toLowerCase()),
          )) {
    return TorrentRejection.titleMismatch;
  }
  // Brackets often hold the year, e.g. "Dune [2021]"; keep their contents.
  final dated = name.replaceAll(RegExp(r'[._]'), ' ');
  // A series' year sits by its title; one after the episode marker is
  // usually the air date, e.g. "Show S05E01 2023".
  final episodeAt = query.isSeries ? _season.firstMatch(dated)?.start : null;
  final years = RegExp(r'\b((?:19|20)\d{2})\b')
      .allMatches(dated)
      .where((m) => episodeAt == null || m.start < episodeAt)
      .where(
        (m) => !_normalize(query.title).startsWith(
          _normalize(
            dated.substring(0, m.end).replaceAll(RegExp(r'\[[^\]]*\]'), ''),
          ),
        ),
      );
  final year = years.isEmpty ? null : years.first;
  if (query.year != null && year != null && integer(year[1]) != query.year) {
    return TorrentRejection.yearMismatch;
  }
  if (!trustedIdentity) {
    final markers = _marker
        .allMatches(clean)
        .where(
          (m) =>
              !_normalize(query.title)
                  .startsWith(_normalize(clean.substring(0, m.end))),
        );
    final marker = markers.isEmpty ? null : markers.first;
    final title =
        (marker == null
                ? clean.replaceFirst(
                    RegExp(r'\s+(mkv|mp4|avi)$', caseSensitive: false),
                    '',
                  )
                : clean.substring(0, marker.start))
            .replaceAll(RegExp(r'\[[^\]]*\]'), '')
            .trim();
    // Short and numeric titles require exact comparison; fuzzy matching admits sequels.
    if (_numbers(title).join(',') != _numbers(query.title).join(',')) {
      return TorrentRejection.titleMismatch;
    }
    final exact = _normalize(title) == _normalize(query.title);
    if (!exact &&
        (RegExp(r'\d').hasMatch(query.title) ||
            _normalize(query.title).length < 8 ||
            titleSimilarity(query.title, title) < .88)) {
      return TorrentRejection.titleMismatch;
    }
    // A near title alone admits neighbours like "The Avenger" for "The
    // Avengers"; a movie must then confirm its year too.
    if (!exact && !query.isSeries && query.year != null && year == null) {
      return TorrentRejection.titleMismatch;
    }
  }
  if (query.languages.isNotEmpty) {
    // Keep bracketed language hints, but never count language words in titles.
    final raw = name.replaceAll(RegExp(r'[._]'), ' ');
    final metadata = _marker
        .allMatches(raw)
        .where(
          (m) => !_normalize(query.title).startsWith(
            _normalize(
              raw.substring(0, m.end).replaceAll(RegExp(r'\[[^\]]*\]'), ''),
            ),
          ),
        )
        .firstOrNull;
    if (metadata == null) return TorrentRejection.languageUnconfirmed;
    // A subtitles-only marker cannot establish the preferred audio language.
    final lower = raw
        .substring(metadata.start)
        .toLowerCase()
        .replaceAll(
          RegExp(r'\b(?:subs?|subtitles|subbed)\b\s*[:=-]?\s*\w+\b'),
          '',
        )
        .replaceAll(RegExp(r'\b\w+[\s-]+(?:subs?|subtitles|subbed)\b'), '');
    if (!query.languages.any(
      (language) => RegExp(
        '\\b(?:${languageTokens(language).map(RegExp.escape).join('|')})\\b',
      ).hasMatch(lower),
    )) {
      return TorrentRejection.languageUnconfirmed;
    }
  }
  return null;
}

const _romans = {
  'ii': 2,
  'iii': 3,
  'iv': 4,
  'vi': 6,
  'vii': 7,
  'viii': 8,
  'ix': 9,
  'xi': 11,
  'xii': 12,
  'xiii': 13,
  'xiv': 14,
  'xv': 15,
  'xvi': 16,
  'xvii': 17,
  'xviii': 18,
  'xix': 19,
  'xx': 20,
};
final _number = RegExp(
  '\\b(?:\\d+|${_romans.keys.join('|')})\\b|\\d+',
  caseSensitive: false,
);

/// Sequel numbers in a title, reading Roman numerals so "Part II" and
/// "Part III" differ. Single letters (I, V, X) are too often words.
List<String> _numbers(String title) => [
  for (final m in _number.allMatches(title))
    '${_romans[m[0]!.toLowerCase()] ?? m[0]}',
];

DateTime? unixDate(Object? value) {
  final seconds = integer(value);
  if (seconds == null || seconds < 0 || seconds > 253402300799) return null;
  return DateTime.fromMillisecondsSinceEpoch(seconds * 1000, isUtc: true);
}

String normalizeLanguage(String language) =>
    switch (language.trim().toLowerCase()) {
      'english' || 'eng' => 'en',
      'french' || 'fre' || 'fra' => 'fr',
      'spanish' || 'spa' => 'es',
      'german' || 'ger' || 'deu' => 'de',
      'japanese' || 'jpn' => 'ja',
      'hindi' || 'hin' => 'hi',
      'italian' || 'ita' => 'it',
      _ => language.trim().toLowerCase(),
    };
List<String> languageTokens(String language) =>
    switch (normalizeLanguage(language)) {
      'en' => ['english', 'eng', 'en'],
      'fr' => ['french', 'fre', 'fra', 'fr'],
      'es' => ['spanish', 'spa', 'es'],
      'de' => ['german', 'ger', 'deu', 'de'],
      'ja' => ['japanese', 'jpn', 'ja'],
      'hi' => ['hindi', 'hin', 'hi'],
      'it' => ['italian', 'ita', 'it'],
      _ => [normalizeLanguage(language)],
    };
