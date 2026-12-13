import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../app/services.dart';
import '../shared/persistence/json_file_store.dart';
import 'client.dart';

final _log = Logger('sentorr.tmdb');

/// IMDb ids of movies, series and episodes mapped to TMDB. A mapping never
/// changes, so devices merge them by union and keep them for good.
class TmdbIdsSnapshot {
  const TmdbIdsSnapshot([this.ids = const {}]);

  final Map<String, TmdbRef> ids;

  static final _imdb = RegExp(r'^tt\d{1,12}$');
  static final _ref = RegExp(
    r'^(?:movie/(\d{1,12})|tv/(\d{1,12})(?:/(\d{1,5})/(\d{1,5}))?)$',
  );

  /// Ours win the rare disagreement, so a mapping stays put once used.
  TmdbIdsSnapshot merge(TmdbIdsSnapshot other) =>
      TmdbIdsSnapshot({...other.ids, ...ids});

  /// Whether [other] adds nothing.
  bool covers(TmdbIdsSnapshot other) => other.ids.keys.every(ids.containsKey);

  Map<String, dynamic> toJson() => {
    'ids': {
      for (final MapEntry(key: imdb, value: r) in ids.entries)
        imdb: !r.tv
            ? 'movie/${r.id}'
            : r.season == null
            ? 'tv/${r.id}'
            : 'tv/${r.id}/${r.season}/${r.episode}',
    },
  };

  /// Skips what is not a mapping.
  static TmdbIdsSnapshot fromJson(Object? json) {
    final saved = json is Map<String, dynamic> ? json['ids'] : null;
    return TmdbIdsSnapshot({
      if (saved is Map<String, dynamic>)
        for (final e in saved.entries)
          if (_imdb.hasMatch(e.key) && e.value is String)
            if (_ref.firstMatch(e.value as String) case final m?)
              e.key: (
                tv: m[1] == null,
                id: int.parse(m[1] ?? m[2]!),
                season: m[3] == null ? null : int.parse(m[3]!),
                episode: m[4] == null ? null : int.parse(m[4]!),
              ),
    });
  }
}

/// This device's mappings, asking TMDB for those it lacks.
class TmdbIds {
  TmdbIds(this._store, this._client, {this.onChanged});

  final JsonFileStore Function() _store;
  final TmdbClient Function() _client;

  /// Told after each change is saved, so paired devices hear.
  final void Function()? onChanged;

  Future<void>? _loading;
  Future<void> _tail = Future.value();
  TmdbIdsSnapshot _snapshot = const TmdbIdsSnapshot();

  /// Titles TMDB has no match for, asked again next launch.
  final _missing = <String>{};

  /// What is known so far; empty until loaded.
  TmdbIdsSnapshot get snapshot => _snapshot;

  /// The TMDB title for [imdbId], or null when there is none or TMDB
  /// cannot be reached. Rethrows cancellation.
  Future<TmdbRef?> find(String imdbId, {CancelToken? cancelToken}) async {
    await load();
    if (_snapshot.ids[imdbId] case final ref?) return ref;
    if (_missing.contains(imdbId)) return null;
    final TmdbRef? ref;
    try {
      ref = await _client().find(imdbId, cancelToken: cancelToken);
    } on DioException catch (error) {
      if (CancelToken.isCancel(error)) rethrow;
      _log.info(
        'TMDB lookup for $imdbId failed '
        '(${error.response?.statusCode ?? error.type.name})',
      );
      return null;
    }
    if (ref == null) {
      _missing.add(imdbId);
      return null;
    }
    await _update(TmdbIdsSnapshot({imdbId: ref}));
    return ref;
  }

  /// Adds another device's mappings.
  Future<void> merge(TmdbIdsSnapshot other) =>
      other.ids.isEmpty ? Future.value() : _update(other);

  /// Reads what this device has, once; sync hears of it when there is any.
  Future<void> load() => _loading ??= () async {
    try {
      _snapshot = TmdbIdsSnapshot.fromJson(await _store().read());
    } catch (_) {
      _loading = null;
      rethrow;
    }
    if (_snapshot.ids.isNotEmpty) onChanged?.call();
  }();

  Future<void> _update(TmdbIdsSnapshot change) {
    final result = _tail.then((_) async {
      await load();
      if (_snapshot.covers(change)) return;
      final next = _snapshot.merge(change);
      await _store().write({'version': 1, ...next.toJson()});
      _snapshot = next;
      onChanged?.call();
    });
    _tail = result.then((_) {}, onError: (Object _) {});
    return result;
  }
}

/// Bumped as mappings are added, for sync to listen to.
final tmdbIdsRevisionProvider = NotifierProvider<TmdbIdsRevision, int>(
  TmdbIdsRevision.new,
);

class TmdbIdsRevision extends Notifier<int> {
  @override
  int build() => 0;

  void bump() => state++;
}

final tmdbIdsProvider = Provider<TmdbIds>((ref) {
  JsonFileStore? store;
  final ids = TmdbIds(
    () => store ??= JsonFileStore(ref.read(appPathsProvider).tmdbIdsFile),
    () => TmdbClient(ref.read(networkClientProvider).dio),
    onChanged: () {
      if (ref.mounted) ref.read(tmdbIdsRevisionProvider.notifier).bump();
    },
  );
  // Sync reads this first, before anything is looked up.
  unawaited(
    ids.load().catchError((Object error) {
      _log.info('Saved TMDB ids could not be read ($error)');
    }),
  );
  return ids;
});
