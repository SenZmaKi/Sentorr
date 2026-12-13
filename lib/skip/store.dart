import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/services.dart';
import '../settings/skip_settings.dart';
import '../shared/persistence/json_file_store.dart';
import 'detect/season_match.dart';
import 'models.dart';

final skipStoreProvider = Provider<SkipStore>(
  (ref) =>
      SkipStore(JsonFileStore(ref.watch(appPathsProvider).skipSegmentsFile)),
);

/// What one episode left behind: fingerprints of its opening and ending
/// windows, compared with later episodes of its season, and the segments
/// found for it, reused when it plays again.
class EpisodeRecord {
  const EpisodeRecord({
    this.mediaKey,
    this.head,
    this.tail,
    this.segments = const {},
  });

  /// Own timestamps and fingerprints belong to this particular file/cut.
  final String? mediaKey;

  final PrintWindow? head, tail;
  final Map<SegmentKind, Segment> segments;

  EpisodeRecord copyWith({
    PrintWindow? head,
    PrintWindow? tail,
    Map<SegmentKind, Segment>? segments,
  }) => EpisodeRecord(
    mediaKey: mediaKey,
    head: head ?? this.head,
    tail: tail ?? this.tail,
    segments: segments ?? this.segments,
  );

  Map<String, dynamic> toJson() => {
    'mediaKey': ?mediaKey,
    if (head case final w?) 'head': _window(w),
    if (tail case final w?) 'tail': _window(w),
    'segments': {
      for (final s in segments.values)
        s.kind.name: {
          'start': s.start.inMilliseconds,
          'end': ?s.end?.inMilliseconds,
          'source': s.source.name,
        },
    },
  };

  static EpisodeRecord fromJson(Map<String, dynamic> json) {
    final segments = <SegmentKind, Segment>{};
    final saved = json['segments'];
    if (saved is Map<String, dynamic>) {
      for (final kind in SegmentKind.values) {
        final s = saved[kind.name];
        if (s is! Map<String, dynamic> || s['start'] is! int) continue;
        final source = SkipSource.values
            .where((v) => v.name == s['source'])
            .firstOrNull;
        if (source == null) continue;
        segments[kind] = Segment(
          kind,
          Duration(milliseconds: s['start'] as int),
          s['end'] is int ? Duration(milliseconds: s['end'] as int) : null,
          source,
        );
      }
    }
    return EpisodeRecord(
      mediaKey: json['mediaKey'] is String ? json['mediaKey'] as String : null,
      head: _readWindow(json['head']),
      tail: _readWindow(json['tail']),
      segments: segments,
    );
  }
}

Map<String, Object> _window(PrintWindow w) => {
  'start': w.start,
  'points': base64Encode(
    w.points.buffer.asUint8List(w.points.offsetInBytes, w.points.lengthInBytes),
  ),
};

PrintWindow? _readWindow(Object? json) {
  if (json is! Map<String, dynamic>) return null;
  final start = json['start'], points = json['points'];
  if (start is! num || points is! String) return null;
  try {
    final bytes = base64Decode(points);
    if (bytes.length % 4 != 0) return null;
    return PrintWindow(
      Uint8List.fromList(bytes).buffer.asUint32List(),
      start.toDouble(),
    );
  } on FormatException {
    return null;
  }
}

/// Per-season records, keyed `seriesId/season`, kept bounded: the most
/// recently used seasons, and within each the most recent episodes.
class SkipStore {
  SkipStore(this._store);

  final JsonFileStore _store;
  static const maxSeasons = 60, maxEpisodes = 8;

  Future<Map<String, dynamic>>? _loading;

  Future<Map<String, dynamic>> _all() => _loading ??= _store.read().then(
    (json) => {...?json?['seasons'] as Map<String, dynamic>?},
  );

  /// Records of [season]'s episodes, by episode number.
  Future<Map<int, EpisodeRecord>> season(String season) async {
    final entry = (await _all())[season];
    final episodes = entry is Map<String, dynamic> ? entry['episodes'] : null;
    if (episodes is! Map<String, dynamic>) return {};
    return {
      for (final e in episodes.entries)
        if (int.tryParse(e.key) case final number?)
          if (e.value is Map<String, dynamic>)
            number: EpisodeRecord.fromJson(e.value as Map<String, dynamic>),
    };
  }

  /// Forgets every season, as if nothing had been watched.
  Future<void> clear() async {
    _loading = Future.value(<String, dynamic>{});
    await _store.write({'version': 1, 'seasons': <String, dynamic>{}});
  }

  Future<void> save(String season, int episode, EpisodeRecord record) async {
    final all = await _all();
    final entry = all.remove(season);
    final episodes = <String, dynamic>{
      ...?(entry is Map<String, dynamic> ? entry['episodes'] : null)
          as Map<String, dynamic>?,
    }..remove('$episode');
    episodes['$episode'] = record.toJson();
    while (episodes.length > maxEpisodes) {
      episodes.remove(episodes.keys.first);
    }
    // Re-inserted last: the map's order is least to most recently used.
    all[season] = {'episodes': episodes};
    while (all.length > maxSeasons) {
      all.remove(all.keys.first);
    }
    await _store.write({'version': 1, 'seasons': all});
  }
}
