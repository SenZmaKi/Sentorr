/// What a release says about its audio, against the languages asked for.
enum AudioMatch {
  /// Names one of them, or counts as one by naming none.
  wanted,

  /// Doesn't say, or only that it has several.
  unknown,

  /// Names only others.
  other,
}

/// Matches [text], a release's metadata without subtitle markers, against
/// the [languages] asked for. Releases name dubs and foreign audio but
/// seldom the usual language, [unnamed]: English, or Japanese for anime.
AudioMatch matchAudio(
  Set<String> languages,
  String text, {
  String unnamed = 'en',
}) {
  if (languages.isEmpty) return AudioMatch.wanted;
  final lower = text.toLowerCase();
  bool names(Iterable<String> tokens) =>
      RegExp('\\b(?:${tokens.map(RegExp.escape).join('|')})\\b')
          .hasMatch(lower);
  if (languages.any((l) => names(languageTokens(l)))) return AudioMatch.wanted;
  if (names(_several)) return AudioMatch.unknown;
  if (names(_named)) return AudioMatch.other;
  return languages.map(normalizeLanguage).contains(unnamed)
      ? AudioMatch.wanted
      : AudioMatch.unknown;
}

const _several = ['multi', 'multi5', 'dual', 'dual-audio', 'dubbed'];

/// Two-letter codes are left out: "it" and "es" are also ordinary words.
final _named = {
  for (final code in ['en', 'fr', 'es', 'de', 'ja', 'hi', 'it'])
    ...languageTokens(code).where((t) => t.length > 2),
  ...[
    'arabic',
    'chinese',
    'czech',
    'danish',
    'dutch',
    'finnish',
    'greek',
    'hebrew',
    'hungarian',
    'korean',
    'mandarin',
    'norwegian',
    'polish',
    'portuguese',
    'romanian',
    'russian',
    'swedish',
    'tamil',
    'telugu',
    'thai',
    'turkish',
    'ukrainian',
    'vietnamese',
  ],
};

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
      'fr' => ['french', 'truefrench', 'fre', 'fra', 'vff', 'fr'],
      'es' => ['spanish', 'castellano', 'latino', 'spa', 'es'],
      'de' => ['german', 'ger', 'deu', 'de'],
      'ja' => ['japanese', 'jpn', 'ja'],
      'hi' => ['hindi', 'hin', 'hi'],
      'it' => ['italian', 'ita', 'it'],
      _ => [normalizeLanguage(language)],
    };
