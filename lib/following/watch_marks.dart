import '../player/models.dart';
import '../shared/state_clock.dart';
import 'episode_number.dart';
import 'watch_place.dart';

/// An episode to mark: its IMDb id, and its place where that is known.
typedef EpisodeRef = ({String id, int? season, int? episode});

EpisodeRef refOf(PlaybackItem item) =>
    (id: item.id, season: item.season, episode: item.episode);

/// One episode marked watched or unwatched. The number is the one it had
/// then; its id says which episode it is, should IMDb renumber it.
class EpisodeMark {
  const EpisodeMark({
    required this.season,
    required this.episode,
    required this.watched,
    required this.revision,
    required this.seconds,
  });

  final int? season, episode;
  final bool watched;
  final int revision;

  /// When it was marked, in seconds since the epoch.
  final int seconds;

  DateTime get at => DateTime.fromMillisecondsSinceEpoch(seconds * 1000);

  /// Null for an episode without a number, and for specials: neither says
  /// how far into a series the viewer is.
  EpisodeNumber? get number => switch ((season, episode)) {
    (final s?, final e?) when s > 0 => (season: s, episode: e),
    _ => null,
  };

  /// The later change; made apart at the same revision, unwatched stands,
  /// as nothing is then deleted for having been watched.
  static EpisodeMark latest(EpisodeMark a, EpisodeMark b) {
    var order = a.revision - b.revision;
    if (order == 0 && a.watched != b.watched) order = a.watched ? -1 : 1;
    if (order == 0) order = a.seconds - b.seconds;
    if (order == 0) order = (a.season ?? -1) - (b.season ?? -1);
    if (order == 0) order = (a.episode ?? -1) - (b.episode ?? -1);
    return order >= 0 ? a : b;
  }

  /// `id episode revision seconds`, then `0` when unwatched: long series
  /// have a thousand of these. An unknown number is `-`.
  String encode(String id) =>
      '$id ${episode ?? '-'} $revision $seconds${watched ? '' : ' 0'}';

  static (String, EpisodeMark)? decode(int? season, Object? value) {
    if (value is! String) return null;
    final parts = value.split(' ');
    if (parts.length != 4 && !(parts.length == 5 && parts[4] == '0')) {
      return null;
    }
    final episode = int.tryParse(parts[1]);
    final revision = int.tryParse(parts[2]), seconds = int.tryParse(parts[3]);
    if (parts[0].isEmpty ||
        (episode == null && parts[1] != '-') ||
        revision == null ||
        !isValidRevision(revision) ||
        seconds == null ||
        seconds.abs() > _maxSeconds) {
      return null;
    }
    return (
      parts[0],
      EpisodeMark(
        season: season,
        episode: episode,
        watched: parts.length == 4,
        revision: revision,
        seconds: seconds,
      ),
    );
  }

  static const _maxSeconds = 8640000000000;
}

/// What the viewer watched of one series, episode by episode: the latest
/// change to each, seasons marked unwatched as a whole, and where they are.
class WatchMarks {
  WatchMarks({this.episodes = const {}, this.resets = const {}, this.place});

  static final none = WatchMarks();

  /// By IMDb id.
  final Map<String, EpisodeMark> episodes;

  /// The revision at which each season was marked unwatched as a whole,
  /// which needs none of its episodes known. Later marks stand.
  final Map<int, int> resets;
  final WatchPlace? place;

  /// Whether [id] was marked watched or unwatched; null when nothing was
  /// said about it.
  bool? watched(String id, {int? season}) {
    final mark = episodes[id], reset = resets[season ?? mark?.season];
    if (mark != null && (reset == null || mark.revision > reset)) {
      return mark.watched;
    }
    return reset == null ? null : false;
  }

  /// The furthest episode marked either way, and when first.
  late final ({EpisodeNumber number, DateTime at})? furthest = () {
    ({EpisodeNumber number, DateTime at})? found;
    for (final mark in episodes.values) {
      final number = mark.number;
      if (number == null) continue;
      final order = found == null ? 1 : compareEpisodes(number, found.number);
      if (order > 0 || (order == 0 && mark.at.isBefore(found!.at))) {
        found = (number: number, at: mark.at);
      }
    }
    return found;
  }();

  /// Whether anything was marked unwatched.
  late final hasUnwatched =
      resets.isNotEmpty || episodes.values.any((m) => !m.watched);

  WatchMarks mark(
    Iterable<EpisodeRef> refs, {
    required bool watched,
    required int revision,
    required DateTime now,
  }) => WatchMarks(
    episodes: {
      ...episodes,
      for (final ref in refs)
        ref.id: EpisodeMark(
          season: ref.season,
          episode: ref.episode,
          watched: watched,
          revision: revision,
          seconds: now.millisecondsSinceEpoch ~/ 1000,
        ),
    },
    resets: resets,
    place: place,
  );

  WatchMarks reset(Iterable<int> seasons, int revision) => WatchMarks(
    episodes: episodes,
    resets: {...resets, for (final season in seasons) season: revision},
    place: place,
  );

  WatchMarks at(WatchPlace? place) =>
      WatchMarks(episodes: episodes, resets: resets, place: place);

  /// The latest change to each episode and season from either side.
  WatchMarks merge(WatchMarks other) {
    if (identical(this, other) || other.isEmpty) return this;
    if (isEmpty) return other;
    return WatchMarks(
      episodes: {
        ...episodes,
        for (final MapEntry(key: id, value: mark) in other.episodes.entries)
          id: switch (episodes[id]) {
            final mine? => EpisodeMark.latest(mine, mark),
            null => mark,
          },
      },
      resets: {
        ...resets,
        for (final MapEntry(key: season, value: at) in other.resets.entries)
          season: switch (resets[season]) {
            final mine? when mine > at => mine,
            _ => at,
          },
      },
      place: WatchPlace.latest(place, other.place),
    );
  }

  /// Without what is not newer than a removal of the series.
  WatchMarks after(int revision, DateTime at) {
    bool newer(int r, DateTime? t) => compareRevision(r, t, revision, at) > 0;
    return WatchMarks(
      episodes: {
        for (final MapEntry(key: id, value: mark) in episodes.entries)
          if (newer(mark.revision, mark.at)) id: mark,
      },
      resets: {
        for (final MapEntry(key: season, value: r) in resets.entries)
          if (newer(r, null)) season: r,
      },
      place: switch (place) {
        final p? when newer(p.revision, p.at) => p,
        _ => null,
      },
    );
  }

  bool get isEmpty => episodes.isEmpty && resets.isEmpty && place == null;

  Iterable<int> get revisions => [
    for (final mark in episodes.values) mark.revision,
    ...resets.values,
    ?place?.revision,
  ];

  Map<String, dynamic> toJson() => _json;

  /// Kept, as every save writes all series but changes one.
  late final Map<String, dynamic> _json = () {
    final seasons = <int?, List<(String, EpisodeMark)>>{};
    for (final MapEntry(key: id, value: mark) in episodes.entries) {
      (seasons[mark.season] ??= []).add((id, mark));
    }
    final order = seasons.keys.toList()
      ..sort((a, b) => (a ?? -1).compareTo(b ?? -1));
    return {
      if (episodes.isNotEmpty)
        'episodes': {
          for (final season in order)
            '${season ?? '-'}': [
              for (final (id, mark)
                  in seasons[season]!..sort((a, b) {
                    final by = (a.$2.episode ?? -1) - (b.$2.episode ?? -1);
                    return by != 0 ? by : a.$1.compareTo(b.$1);
                  }))
                mark.encode(id),
            ],
        },
      if (resets.isNotEmpty)
        'unwatchedSeasons': {
          for (final season in resets.keys.toList()..sort())
            '$season': resets[season],
        },
      if (place != null) 'place': place!.toJson(),
    };
  }();

  /// Skips what is not a mark; [isValid] says whether any would be.
  static WatchMarks fromJson(Object? json) => _read(json, () {});

  /// Whether nothing in [json] would be skipped, for shared state that is
  /// refused as a whole rather than recovered.
  static bool isValid(Object? json) {
    var valid = json == null || json is Map<String, dynamic>;
    _read(json, () => valid = false);
    return valid;
  }

  static WatchMarks _read(Object? json, void Function() skipped) {
    if (json is! Map<String, dynamic>) return none;
    final marks = <String, EpisodeMark>{}, resets = <int, int>{};
    final seasons = json['episodes'], unwatched = json['unwatchedSeasons'];
    if (seasons is Map<String, dynamic>) {
      for (final MapEntry(:key, :value) in seasons.entries) {
        final season = int.tryParse(key);
        if (value is! List || (season == null && key != '-')) {
          skipped();
          continue;
        }
        for (final encoded in value) {
          if (EpisodeMark.decode(season, encoded) case (final id, final mark)) {
            final held = marks[id];
            marks[id] = held == null ? mark : EpisodeMark.latest(held, mark);
          } else {
            skipped();
          }
        }
      }
    } else if (seasons != null) {
      skipped();
    }
    if (unwatched is Map<String, dynamic>) {
      for (final MapEntry(:key, :value) in unwatched.entries) {
        final season = int.tryParse(key);
        if (season != null && value is int && isValidRevision(value)) {
          resets[season] = value;
        } else {
          skipped();
        }
      }
    } else if (unwatched != null) {
      skipped();
    }
    final place = WatchPlace.fromJson(json['place']);
    if (place == null && json['place'] != null) skipped();
    return WatchMarks(episodes: marks, resets: resets, place: place);
  }
}
