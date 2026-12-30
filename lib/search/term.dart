final _imdbId = RegExp(r'^(tt|nm)\d{5,}$', caseSensitive: false);
final _imdbLink = RegExp(
  r'imdb\.com/(?:[a-z-]+/)?(?:title|name)/((?:tt|nm)\d+)',
  caseSensitive: false,
);
final _episodeSuffix = RegExp(
  r'[\s,:-]+(?:s\d{1,2}(?:\s*e\d{1,3})?|season\s+\d+(?:\s+episode\s+\d+)?)$',
  caseSensitive: false,
);

/// The IMDb id [typed] is or links to, if any.
String? imdbIdIn(String typed) {
  final text = typed.trim();
  final id = _imdbId.hasMatch(text) ? text : _imdbLink.firstMatch(text)?[1];
  return id?.toLowerCase();
}

/// What to ask IMDb for: the id in a link, or the title without the season
/// or episode after it, which no title contains.
String searchTermOf(String typed) =>
    imdbIdIn(typed) ?? typed.trim().replaceFirst(_episodeSuffix, '');
