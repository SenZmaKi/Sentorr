import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:logging/logging.dart';

import '../../shared/net/cache.dart';
import '../../shared/net/cache_tiers.dart';
import '../../shared/net/response_size_limit.dart';
import '../models.dart';
import '../diagnostics.dart';
import '../cancel_link.dart';

abstract interface class TorrentSource {
  TorrentSourceId get id;
  bool supports(TorrentQuery query);
  Future<List<TorrentRelease>> search(
    TorrentQuery query, {
    CancelToken? cancelToken,
  });
}

/// Optional reporting seam for adapters; retains the simple search API.
abstract interface class DiagnosticTorrentSource implements TorrentSource {
  Future<List<TorrentRelease>> searchWithDiagnostics(
    TorrentQuery query, {
    CancelToken? cancelToken,
    required void Function(TorrentRejection) onRejected,
  });
}

final _log = Logger('sentorr.torrents.sources');
final _activityKey = Object();

/// What one source search has been doing on the network.
class SourceActivity {
  /// Answered from an offline cache fallback, which may be older than the
  /// search cache's freshness window.
  bool stale = false;

  /// Runs while a request is out, timing the current one.
  final waiting = Stopwatch();
  void Function()? onRequest;
}

/// Runs [search] noting in [activity] what its source requests do.
Future<T> trackActivity<T>(
  SourceActivity activity,
  Future<T> Function() search,
) => runZoned(search, zoneValues: {_activityKey: activity});

/// Uses the app transport's bounded rate-limit retry and concurrency controls.
/// Results are cached briefly when [isResult] recognizes them, so error
/// pages and access challenges are retried instead of replayed.
class SourceClient {
  SourceClient(this.dio);
  final Dio dio;

  /// Bounds a source that keeps trickling bytes inside the idle timeout,
  /// so one slow site cannot hold back every other source's results.
  static const deadline = Duration(seconds: 30);

  /// Search pages and API answers are small; a larger body is not one.
  static const maxResponseBytes = 4 * 1024 * 1024;

  Future<Object?> get(
    Uri uri, {
    CancelToken? cancelToken,
    bool html = false,
    required bool Function(Object? body) isResult,
  }) async {
    final request = CancelToken();
    final link = linkCancel(cancelToken, request);
    final activity = Zone.current[_activityKey] as SourceActivity?;
    activity?.waiting.reset();
    activity?.waiting.start();
    activity?.onRequest?.call();
    try {
      return await _get(uri, request, html: html, isResult: isResult).timeout(
        deadline,
        onTimeout: () => throw SourceException(
          'No complete response within ${deadline.inSeconds}s',
        ),
      );
    } finally {
      activity?.waiting.stop();
      link.detach();
      request.cancel('Source request finished');
    }
  }

  Future<Object?> _get(
    Uri uri,
    CancelToken cancelToken, {
    required bool html,
    required bool Function(Object? body) isResult,
  }) async {
    final response = await dio.getUri<Object?>(
      uri,
      cancelToken: cancelToken,
      options: Options(
        responseType: ResponseType.plain,
        headers: {'Accept': html ? 'text/html' : 'application/json'},
        sendTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(seconds: 20),
        extra: {
          ...cachedRequest(
            CacheTier.liveSearch,
            isValid: (data) => isResult(html ? data : jsonDecode('$data')),
          ),
          maxResponseBytesKey: maxResponseBytes,
        },
      ),
    );
    if (response.statusCode != 200) {
      throw SourceException('HTTP ${response.statusCode}');
    }
    if (isOfflineFallback(response)) {
      _log.info('${uri.host} unreachable; using its stale cached results');
      (Zone.current[_activityKey] as SourceActivity?)?.stale = true;
    }
    if (html) return response.data;
    try {
      return response.data is String
          ? jsonDecode(response.data as String)
          : response.data;
    } on FormatException {
      throw const SourceException('Invalid JSON / access challenge');
    }
  }
}
