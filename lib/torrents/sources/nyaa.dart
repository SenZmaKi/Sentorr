import 'package:dio/dio.dart';
import 'package:html/parser.dart' as html;
import 'package:html/dom.dart';
import 'package:logging/logging.dart';

import '../diagnostics.dart';
import '../anime/adapter.dart';
import '../models.dart';
import '../parsing.dart';
import 'source.dart';
import 'specialized_source.dart';

final _log = Logger('sentorr.torrents.nyaa');

/// Nyaa supplements general indexes for titles catalogued as Animation.
/// English-translated anime is the same category used by Senpwai.
class NyaaSource extends SpecializedTorrentSource {
  NyaaSource(
    Dio dio, {
    this.endpointResolver,
    this.animeAdapter,
    String endpoint = 'https://nyaa.si/',
    // ignore: prefer_initializing_formals
  }) : _endpoint = endpoint,
       client = SourceClient(dio);

  static final _requests = SourceRequestGate(5);
  final SourceClient client;
  final AnimeTorrentAdapter? animeAdapter;
  final String _endpoint;
  final String Function()? endpointResolver;
  String get endpoint => endpointResolver?.call() ?? _endpoint;

  @override
  TorrentSourceId get id => TorrentSourceId.nyaa;

  @override
  bool appliesTo(TorrentQuery query) => query.hasGenre('Animation');

  @override
  Future<List<TorrentRelease>> searchWithDiagnostics(
    TorrentQuery query, {
    CancelToken? cancelToken,
    required void Function(TorrentRejection) onRejected,
  }) async {
    if (!supports(query)) return [];
    final anime = await animeAdapter?.adapt(query, cancelToken: cancelToken);
    if (anime == null) {
      return _search(
        query,
        searchText: query.searchText,
        anime: null,
        cancelToken: cancelToken,
        onRejected: onRejected,
      );
    }
    final found = <String, TorrentRelease>{};
    final searched = <String>{};
    Object? failed;
    StackTrace? failureStack;
    Future<List<TorrentRelease>> search(String text) async {
      try {
        return await _search(
          query,
          searchText: text,
          anime: anime,
          cancelToken: cancelToken,
          onRejected: onRejected,
        );
      } catch (error, stack) {
        if (cancelToken?.isCancelled ?? false) throw cancelToken!.cancelError!;
        failed = error;
        failureStack = stack;
        _log.info(
          'Anime search "$text" failed: $error; trying other release names',
        );
        return [];
      }
    }

    for (final group in anime.searchGroups) {
      for (final text in group) {
        if (!searched.add(text)) continue;
        final releases = await search(text);
        for (final release in releases) {
          final previous = found[release.infoHash];
          found[release.infoHash] = previous?.merge(release) ?? release;
        }
        if (releases.isNotEmpty) break;
      }
    }
    if (found.isNotEmpty) return found.values.toList();
    for (final title in anime.batchSearchTexts) {
      _log.info(
        'No matching individual anime release; searching "$title" '
        'for explicit episode-range batches',
      );
      final batches = await search(title);
      if (batches.isNotEmpty) return batches;
    }
    if (failed != null) Error.throwWithStackTrace(failed!, failureStack!);
    return [];
  }

  Future<List<TorrentRelease>> _search(
    TorrentQuery query, {
    required String searchText,
    required AnimeTorrentQuery? anime,
    required CancelToken? cancelToken,
    required void Function(TorrentRejection) onRejected,
  }) async {
    final page = await _requests.run(
      () => client.get(
        Uri.parse(endpoint).replace(
          queryParameters: {
            'q': searchText,
            'c': '1_2',
            's': 'seeders',
            'o': 'desc',
            'p': '1',
          },
        ),
        cancelToken: cancelToken,
        html: true,
        isResult: (body) {
          final document = html.parse('$body');
          return document.querySelector('table.torrent-list') != null ||
              _empty(document);
        },
      ),
      cancelToken,
    );
    final document = html.parse('$page');
    final table = document.querySelector('table.torrent-list');
    if (table == null && _empty(document)) return [];
    if (table == null) {
      throw const SourceException('Unrecognized Nyaa search page');
    }
    final releases = <TorrentRelease>[];
    for (final row in table.querySelectorAll('tbody tr')) {
      final cells = row.querySelectorAll('td');
      if (cells.length < 8) {
        onRejected(TorrentRejection.invalidMetadata);
        continue;
      }
      if (cells[0].querySelector('a')?.attributes['title'] !=
          'Anime - English-translated') {
        onRejected(TorrentRejection.nonVideo);
        continue;
      }
      // Comment links follow the title on some rows; select by href.
      final name = cells[1]
          .querySelectorAll('a[href^="/view/"]')
          .where((a) => !(a.attributes['href'] ?? '').contains('#'))
          .firstOrNull
          ?.text
          .trim();
      final magnet = Uri.tryParse(
        cells[2].querySelector('a[href^="magnet:"]')?.attributes['href'] ?? '',
      );
      final hash = magnetHash(magnet);
      final size = parseSize(cells[3].text.trim());
      final seeds = integer(cells[5].text.trim());
      if (name == null ||
          name.isEmpty ||
          hash == null ||
          size == null ||
          size <= 0 ||
          seeds == null) {
        onRejected(TorrentRejection.invalidMetadata);
        continue;
      }
      if (seeds <= 0) {
        onRejected(TorrentRejection.noSeeders);
        continue;
      }
      final check = anime?.check(name);
      final rejection =
          check?.rejection ??
          (anime == null ? releaseRejection(query, name) : null);
      if (rejection != null) {
        onRejected(rejection);
        continue;
      }
      releases.add(
        TorrentRelease(
          source: id,
          name: name,
          infoHash: hash,
          magnet: magnet!,
          torrentUrls: [
            ?torrentHttpUrl(
              cells[2]
                  .querySelector('a[href*="/download/"]')
                  ?.attributes['href'],
              Uri.parse(endpoint),
            ),
          ],
          seeders: seeds,
          sizeBytes: size,
          uploadedAt: unixDate(cells[4].attributes['data-timestamp']),
          resolution: resolutionOf(name),
          isSeasonPack: query.isSeasonPack || (check?.isPack ?? false),
          episodeMapping: check?.mapping,
          isSeriesPack: query.searchSeriesPacks,
          languageUnknown:
              (check?.audio ?? releaseAudio(query, name)) == AudioMatch.unknown,
        ),
      );
    }
    return releases;
  }
}

// Empty search pages omit the table. Require the search site's own markers,
// rather than treating arbitrary challenge/error pages as successful results.
bool _empty(Document page) =>
    (page.querySelector('title')?.text.toLowerCase().contains('nyaa') ??
        false) &&
    page.body != null &&
    page.body!.text.contains('No results found') &&
    RegExp(r'Displaying results 0\s*-\s*0 out of 0 results')
        .hasMatch(page.body!.text);
