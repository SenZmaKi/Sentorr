import 'package:anitomy_dart/anitomy_dart.dart';

import '../diagnostics.dart';
import '../models.dart';
import '../parsing.dart';
import 'episode_mapping.dart';
import 'numbering.dart';
import 'profiles.dart';

class AnimeReleaseCheck {
  const AnimeReleaseCheck({this.rejection, this.mapping, this.isPack = false});
  final TorrentRejection? rejection;
  final AnimeEpisodeMapping? mapping;
  final bool isPack;
}

class AnimeSearchTarget {
  const AnimeSearchTarget(this.titles, this.mapping);
  final List<String> titles;
  final AnimeEpisodeMapping mapping;
}

class AnimeTorrentQuery {
  AnimeTorrentQuery(this.original, this.profile, this.numbering);
  final TorrentQuery original;
  final AnimeProfile profile;
  final AnimeNumbering? numbering;
  List<String> get titles => profile.titles;
  List<String> get installmentTitles =>
      profile.seasonTitles[original.season] ?? const [];

  AnimeEpisodeMapping _mapping(ReleaseNumbering kind) => AnimeEpisodeMapping(
    seriesId: original.imdbId!,
    season: original.season!,
    lastEpisode: numbering?.lastEpisode ?? 9999,
    absoluteOffset: numbering?.offset ?? 0,
    numbering: kind,
  );

  List<AnimeSearchTarget> get targets => [
    if (numbering != null)
      AnimeSearchTarget([
        ...titles,
        ...installmentTitles,
      ], _mapping(ReleaseNumbering.absolute)),
    if (numbering != null && installmentTitles.isNotEmpty)
      AnimeSearchTarget(installmentTitles, _mapping(ReleaseNumbering.season)),
  ];

  /// Each group is one numbering vocabulary, with alternate spellings. Search
  /// both season and bare-number groups so either can contribute candidates.
  List<List<String>> get searchGroups => [
    {
      original.searchText,
      for (final title in titles)
        TorrentQuery(
          title: title,
          season: original.season,
          episode: original.episode,
          searchStyle: original.searchStyle,
        ).searchText,
    }.toList(),
    for (final target in targets)
      [
        for (final title in target.titles)
          '$title ${target.mapping.releaseEpisode(original.episode!).toString().padLeft(2, '0')}',
      ],
  ];

  List<String> get searchTexts =>
      searchGroups.expand((g) => g).toSet().toList();
  String get searchText => searchTexts.first;
  List<String> get batchSearchTexts =>
      <String>{...titles, ...installmentTitles}.toList();

  TorrentRejection? rejection(String name) => check(name).rejection;

  AnimeReleaseCheck check(String name) {
    final parser = Anitomy()..options.parseEpisodeTitle = false;
    parser.parse(name);
    final elements = parser.elements;
    AnimeReleaseCheck reject(TorrentRejection reason) =>
        AnimeReleaseCheck(rejection: reason);
    if (elements
        .getAll(ElementCategory.animeType)
        .any((type) => type.toLowerCase() != 'tv')) {
      return reject(TorrentRejection.nonVideo);
    }
    final title = normalizeAnimeTitle(elements.get(ElementCategory.animeTitle));
    bool titled(Iterable<String> aliases) =>
        aliases.any((alias) => normalizeAnimeTitle(alias) == title);
    final seasons = elements
        .getAll(ElementCategory.animeSeason)
        .map(int.tryParse)
        .toList();
    final rawEpisodes = elements.getAll(ElementCategory.episodeNumber);
    final episodes = rawEpisodes.map(int.tryParse).toList();
    if (seasons.any((s) => s == null) || episodes.any((e) => e == null)) {
      return reject(TorrentRejection.ambiguousEpisodes);
    }
    final ss = seasons.cast<int>(), ee = episodes.cast<int>();
    AnimeEpisodeMapping? mapping;
    var pack = false;
    if (ss.isNotEmpty) {
      if (!titled([...titles, ...installmentTitles])) {
        return reject(TorrentRejection.titleMismatch);
      }
      if (ss.length != 1 || ss.single != original.season) {
        return reject(TorrentRejection.seasonMismatch);
      }
      final scene = _mapping(ReleaseNumbering.season);
      if (!scene.matchesNumbers(ss, ee, original.episode!, label: name)) {
        return reject(TorrentRejection.episodeMismatch);
      }
      mapping = scene;
    } else {
      final named = targets.where((t) => titled(t.titles)).toList();
      if (named.isEmpty) return reject(TorrentRejection.titleMismatch);
      if (ee.length == 1) {
        mapping = named
            .where(
              (t) => t.mapping.releaseEpisode(original.episode!) == ee.single,
            )
            .firstOrNull
            ?.mapping;
      } else if (ee.length == 2) {
        final range = RegExp(r'(?<!\d)(\d{1,4})\s*[-–]\s*(\d{1,4})(?!\d)')
            .allMatches(name)
            .where(
              (m) =>
                  int.parse(m[1]!) == ee.first && int.parse(m[2]!) == ee.last,
            )
            .singleOrNull;
        if (range == null || ee.first < 1 || ee.last <= ee.first) {
          return reject(TorrentRejection.ambiguousEpisodes);
        }
        mapping = named
            .where((t) {
              final expected = t.mapping.releaseEpisode(original.episode!);
              return expected >= ee.first && expected <= ee.last;
            })
            .firstOrNull
            ?.mapping;
        pack = true;
      } else {
        return reject(TorrentRejection.ambiguousEpisodes);
      }
      if (mapping == null) return reject(TorrentRejection.episodeMismatch);
    }
    if (original.languages.isNotEmpty) {
      final subtitles = elements.getAll(ElementCategory.subtitles).join(' ');
      final audio = [
        ...elements.getAll(ElementCategory.audioTerm),
        if (!RegExp(r'sub', caseSensitive: false).hasMatch(subtitles))
          ...elements.getAll(ElementCategory.language),
      ].join(' ').toLowerCase();
      if (!original.languages.any(
        (language) => languageTokens(language).any(
          (token) => RegExp('\\b${RegExp.escape(token)}\\b').hasMatch(audio),
        ),
      )) {
        return reject(TorrentRejection.languageUnconfirmed);
      }
    }
    return AnimeReleaseCheck(mapping: mapping, isPack: pack);
  }
}
