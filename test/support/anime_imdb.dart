import 'package:dio/dio.dart';
import 'package:sentorr/imdb/models.dart';
import 'package:sentorr/imdb/repository.dart';

class FakeAnimeImdb extends ImdbRepository {
  FakeAnimeImdb(super.dio);
  List<int> seasons = [1];
  int seasonNumber = 1, episodeNumber = 1122;
  Object? error;
  int calls = 0, pageSize = 50;
  final catalog = <int, List<ImdbEpisode>>{};
  final episodePages = <(int, String?)>[];

  @override
  Future<ImdbTitleDetails> getTitleDetails(
    String id, {
    int previewLimit = 10,
    bool refresh = false,
    CancelToken? cancelToken,
  }) async {
    if (cancelToken?.isCancelled ?? false) throw cancelToken!.cancelError!;
    calls++;
    if (error != null) throw error!;
    return ImdbTitleDetails(
      title: ImdbTitle(id: id, title: 'Anime'),
      seasons: seasons,
      credits: ImdbPage(items: []),
      recommendations: ImdbPage(items: []),
      images: ImdbPage(items: []),
    );
  }

  @override
  Future<ImdbEpisode> getEpisode(
    String id, {
    bool refresh = false,
    CancelToken? cancelToken,
  }) async => ImdbEpisode(
    title: ImdbTitle(id: id, title: 'Episode'),
    seasonNumber: seasonNumber,
    episodeNumber: episodeNumber,
  );

  @override
  Future<ImdbPage<ImdbEpisode>> getEpisodes(
    String id,
    int seasonNumber, {
    int limit = 20,
    String? cursor,
    bool refresh = false,
    CancelToken? cancelToken,
  }) async {
    if (cancelToken?.isCancelled ?? false) throw cancelToken!.cancelError!;
    episodePages.add((seasonNumber, cursor));
    final episodes = catalog[seasonNumber] ?? [];
    final start = int.parse(cursor ?? '0');
    final end = (start + pageSize).clamp(0, episodes.length);
    return ImdbPage(
      items: episodes.sublist(start, end),
      total: episodes.length,
      nextCursor: end < episodes.length ? '$end' : null,
    );
  }
}

List<ImdbEpisode> animeSeason(
  int season,
  int count, {
  bool episodeZero = false,
}) => [
  for (var n = episodeZero ? 0 : 1; n <= count; n++)
    ImdbEpisode(
      title: ImdbTitle(
        id: 'tt$season${n.toString().padLeft(4, '0')}',
        title: 'Episode $n',
      ),
      seasonNumber: season,
      episodeNumber: n,
    ),
];
