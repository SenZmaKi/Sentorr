import 'package:flutter/foundation.dart';

final _punctuation = RegExp(r'[^\p{L}\p{N}\s]', unicode: true);
final _whitespace = RegExp(r'\s+');

/// Words that mean the same thing when looking for a setting: a query word
/// that is, or starts, one of them also finds the rest of its line.
const _synonyms = [
  'share seed upload ratio',
  'folder directory location path',
  'speed bandwidth rate throttle',
  'quality resolution 4k 2160p 1080p 720p 480p',
  'clear delete remove erase wipe',
  'storage disk space',
  'startup login boot autostart',
  'tray minimize menubar',
  'theme appearance dark',
  'notifications alerts notify',
  'language dub dubbed',
  'subtitles captions cc',
  'stutter lag buffering choppy freeze',
  'vpn interface adapter killswitch',
  'reset defaults factory restore',
  'updates upgrade version',
  'artwork images posters covers backdrops',
  'sources sites providers trackers',
];

final _synonymLines = [for (final line in _synonyms) line.split(' ')];

/// Words of a question or a request rather than of a setting.
const _filler = {
  ...{'a', 'an', 'the', 'my', 'i', 'it', 'is', 'do', 'how', 'when'},
  ...{'to', 'in', 'on', 'off', 'of', 'for', 'with', 'and', 'or', 'up'},
  ...{'turn', 'enable', 'disable', 'change', 'set', 'setting', 'settings'},
};

List<String> _words(String value) {
  final text = value
      .replaceAll(_punctuation, ' ')
      .replaceAll(_whitespace, ' ')
      .trim()
      .toLowerCase();
  return text.isEmpty ? const [] : text.split(' ');
}

/// The words of [query] worth finding, or all when it has only filler.
List<String> _queryWords(String query) {
  final words = _words(query);
  final telling = [
    for (final w in words)
      if (!_filler.contains(w)) w,
  ];
  return telling.isEmpty ? words : telling;
}

/// [token] without a plural or "-ing" ending, so "downloads" finds
/// "Download folder" and "pairing" finds "Pair a device".
String _stem(String token) {
  if (token.length >= 6 && token.endsWith('ing')) {
    return token.substring(0, token.length - 3);
  }
  if (token.length >= 5 && token.endsWith('s') && !token.endsWith('ss')) {
    return token.substring(0, token.length - 1);
  }
  return token;
}

/// The synonyms [token] names, by the whole word or, from four letters,
/// its start.
Set<String> _alternatives(String token) {
  final stem = _stem(token);
  return {
    for (final line in _synonymLines)
      if (line.any(
        (w) =>
            w == token ||
            w == stem ||
            (token.length >= 4 && w.startsWith(token)),
      ))
        ...line,
  };
}

/// Optimal string alignment distance: edits, counting a swap of
/// neighbours as one.
int _distance(String a, String b) {
  final d = [
    for (var i = 0; i <= a.length; i++)
      [for (var j = 0; j <= b.length; j++) i == 0 ? j : (j == 0 ? i : 0)],
  ];
  for (var i = 1; i <= a.length; i++) {
    for (var j = 1; j <= b.length; j++) {
      final cost = a[i - 1] == b[j - 1] ? 0 : 1;
      var best = [
        d[i - 1][j] + 1,
        d[i][j - 1] + 1,
        d[i - 1][j - 1] + cost,
      ].reduce((x, y) => x < y ? x : y);
      if (i > 1 && j > 1 && a[i - 1] == b[j - 2] && a[i - 2] == b[j - 1]) {
        best = best < d[i - 2][j - 2] + 1 ? best : d[i - 2][j - 2] + 1;
      }
      d[i][j] = best;
    }
  }
  return d[a.length][b.length];
}

/// Whether [token] starts one of [words], or several written together
/// ("autoplay", "wifi"). Never the middle of a word: "ratio" is no part of
/// "acceleration".
bool _startsExactly(List<String> words, String token) {
  if (words.any((w) => w.startsWith(token))) return true;
  if (token.length < 4) return false;
  for (var i = 0; i < words.length - 1; i++) {
    var run = words[i];
    if (!token.startsWith(run)) continue;
    for (var j = i + 1; j < words.length && run.length < token.length; j++) {
      run += words[j];
    }
    if (run.startsWith(token)) return true;
  }
  return false;
}

/// [_startsExactly], or without the ending of [token].
bool _starts(List<String> words, String token) =>
    _startsExactly(words, token) || _startsExactly(words, _stem(token));

/// Whether [token] is a typo or two away from the start of one of [words],
/// give or take a letter.
bool _nearly(List<String> words, String token) {
  if (token.length < 5) return false;
  final allowed = token.length >= 8 ? 2 : 1;
  return words.any((word) {
    for (var n = token.length - 1; n <= token.length + 1; n++) {
      if (n > word.length) break;
      if (_distance(token, word.substring(0, n)) <= allowed) return true;
    }
    return false;
  });
}

/// The words a setting, or a group of them, is found by.
@immutable
class SettingsTerms {
  const SettingsTerms(this.title, {this.subtitle, this.keywords = ''});

  final String title;
  final String? subtitle;

  /// Other words people use for it, and those of rows it hides for now.
  final String keywords;
}

/// How well a word matched, by where it was found.
abstract final class _Found {
  static const title = 8;
  static const keyword = 6;

  /// The title or a keyword, but for the ending of the word.
  static const stem = 5;
  static const group = 5;
  static const groupKeyword = 4;
  static const titleSynonym = 4;
  static const keywordSynonym = 3;
  static const typo = 3;
  static const subtitle = 2;
  static const category = 1;
}

/// A search typed on the settings page. The page tries it [fuzzy] only
/// when an exact search finds nothing, so typo forgiveness never buries
/// what was asked for under near misses.
@immutable
class SettingsSearch {
  SettingsSearch(this.text, {this.fuzzy = false}) : _query = _queryWords(text);

  final String text;
  final bool fuzzy;
  final List<String> _query;

  /// How well [row] answers the search, 0 for not at all. Every query word
  /// has to be found, in the row or in what it sits under, so "network
  /// speed" and "subtitle size" both work; a query that only names the
  /// [category] has to name all of it.
  int score(SettingsTerms row, {SettingsTerms? group, String? category}) {
    if (_query.isEmpty) return _Found.title;
    final title = _words(row.title);
    final keywords = _words(row.keywords);
    final subtitle = _words(row.subtitle ?? '');
    final groupTitle = _words(group?.title ?? '');
    final groupKeywords = _words(group?.keywords ?? '');
    final categoryWords = _words(category ?? '');

    int findInRow(String token) {
      if (_startsExactly(title, token)) return _Found.title;
      if (_startsExactly(keywords, token)) return _Found.keyword;
      if (_starts(title, token) || _starts(keywords, token)) return _Found.stem;
      if (_starts(groupTitle, token)) return _Found.group;
      if (_starts(groupKeywords, token)) return _Found.groupKeyword;
      final synonyms = _alternatives(token);
      if (synonyms.any((s) => _starts(title, s))) return _Found.titleSynonym;
      if (synonyms.any((s) => _starts(keywords, s))) {
        return _Found.keywordSynonym;
      }
      if (fuzzy &&
          (_nearly(title, token) ||
              _nearly(keywords, token) ||
              _nearly(groupTitle, token))) {
        return _Found.typo;
      }
      if (_starts(subtitle, token)) return _Found.subtitle;
      if (_starts(categoryWords, token)) return _Found.category;
      return 0;
    }

    // A row whose group is about the same thing comes before one that only
    // mentions it.
    int find(String token) {
      final found = findInRow(token);
      final agrees =
          found > _Found.group &&
          (_starts(groupTitle, token) || _starts(groupKeywords, token));
      return agrees ? found + 1 : found;
    }

    final found = _query.map(find).toList();
    // Words the setting writes as one, e.g. "auto download".
    if (found.contains(0)) {
      final joined = _query.join();
      final together =
          _query.length > 1 &&
          (_starts(title, joined) || _starts(keywords, joined));
      return together ? _Found.keyword * _query.length : 0;
    }
    // The category's whole name asks for the category, ahead of anything.
    if (categoryWords.isNotEmpty &&
        categoryWords.every((w) => _query.any((t) => _starts([w], t))) &&
        _query.every((t) => _starts(categoryWords, t))) {
      return _Found.title * (_query.length + 1) + 1;
    }
    if (found.every((f) => f == _Found.category)) return 0;
    final total = found.reduce((a, b) => a + b);
    final named = title.join(' ').startsWith(_words(text).join(' '));
    return named ? total + _Found.title : total;
  }
}
