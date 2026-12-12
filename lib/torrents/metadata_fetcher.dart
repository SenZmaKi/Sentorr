import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:logging/logging.dart';

import 'cancel_link.dart';
import 'models.dart';
import 'metadata_identity.dart';
import 'parsing.dart';

/// Downloads only the chosen release's metadata through the shared transport.
/// A cache miss is a release failure; magnets are never opened here.
class TorrentMetadataFetcher {
  TorrentMetadataFetcher(
    this.dio, {
    this.lookup = InternetAddress.lookup,
    this.allowPrivateNetworks = false,
  });
  final Dio dio;

  /// Resolves each host before it is contacted.
  final HostLookup lookup;

  /// Only for local test fixtures: provider links never reach the viewer's
  /// own network otherwise.
  final bool allowPrivateNetworks;
  static const maxBytes = 8 * 1024 * 1024;
  static const maxRedirects = 5;
  static const requestTimeout = Duration(seconds: 15);
  static final _log = Logger('sentorr.torrents.metadata');

  Future<Uint8List> fetch(TorrentRelease release, CancelToken cancel) async {
    if (infoHash(release.infoHash) == null) {
      throw const SourceException('Invalid torrent info hash');
    }
    final cache = torrentCacheUrl(release.infoHash);
    final urls = {...release.torrentUrls.where((url) => url != cache), cache};
    Object? lastError;
    // One link for every mirror, so a long-lived token gains one listener.
    final link = linkCancel(cancel);
    try {
      for (final url in urls) {
        _checkCancelled(cancel);
        if (torrentHttpUrl(url.toString(), url) == null) continue;
        final token = CancelToken();
        link.attach(token);
        final clock = Stopwatch()..start();
        try {
          final bytes = await _download(url, token).timeout(requestTimeout);
          _checkCancelled(cancel);
          validateMetadataIdentity(bytes, release.infoHash);
          _log.info(
            '${release.infoHash}: ${bytes.length} metadata bytes from '
            '${url.host} in ${clock.elapsedMilliseconds}ms',
          );
          return bytes;
        } on DioException catch (error) {
          _checkCancelled(cancel);
          if (CancelToken.isCancel(error)) rethrow;
          lastError = error;
          _log.info('Metadata download failed from ${url.host}', error);
        } on TimeoutException catch (error) {
          lastError = error;
          _log.info('Metadata download timed out from ${url.host}', error);
        } on FormatException catch (error) {
          lastError = error;
          _log.info('Invalid torrent metadata from ${url.host}', error);
        } on SourceException catch (error) {
          lastError = error;
          _log.info('Invalid metadata response from ${url.host}', error);
        } on IOException catch (error) {
          // A body cut off after the headers arrives unwrapped by Dio.
          _checkCancelled(cancel);
          lastError = error;
          _log.info('Metadata transfer broke off from ${url.host}', error);
        } finally {
          link.detach();
          token.cancel('Metadata request finished');
        }
      }
    } finally {
      link.detach();
    }
    _checkCancelled(cancel);
    throw SourceException('Could not download torrent metadata: $lastError');
  }

  void _checkCancelled(CancelToken token) {
    if (token.isCancelled) throw token.cancelError!;
  }

  /// Follows redirects itself, checking every hop's addresses, so neither
  /// a link nor a redirect reaches a private address.
  Future<Response<ResponseBody>> _get(Uri url, CancelToken cancel) async {
    for (var hop = 0; ; hop++) {
      if (!allowPrivateNetworks &&
          !await publicHost(url.host, lookup: lookup)) {
        _checkCancelled(cancel);
        throw SourceException('Refusing ${url.host}: not a public address');
      }
      _checkCancelled(cancel);
      final response = await dio.getUri<ResponseBody>(
        url,
        cancelToken: cancel,
        options: Options(
          responseType: ResponseType.stream,
          followRedirects: false,
          validateStatus: (status) => status != null && status < 400,
          headers: {
            'Accept': 'application/x-bittorrent, application/octet-stream',
          },
          sendTimeout: requestTimeout,
          receiveTimeout: requestTimeout,
        ),
      );
      final status = response.statusCode ?? 0;
      final location = response.headers.value(HttpHeaders.locationHeader);
      if (status < 300 || status >= 400 || location == null) return response;
      // The redirect's own body is never read; release its connection.
      await response.data?.stream.listen(null).cancel();
      if (hop >= maxRedirects) {
        throw const SourceException('Too many metadata redirects');
      }
      final next = torrentHttpUrl(location, url);
      if (next == null) {
        throw SourceException('Refusing metadata redirect to $location');
      }
      url = next;
    }
  }

  Future<Uint8List> _download(Uri url, CancelToken cancel) async {
    final response = await _get(url, cancel);
    final body = response.data;
    if (response.statusCode != 200 || body == null) {
      throw SourceException('Metadata HTTP ${response.statusCode}');
    }
    final output = BytesBuilder(copy: false);
    final reader = StreamIterator(body.stream);
    final cancelled = cancel.whenCancel.then<bool>((error) => throw error);
    // Bound actual received bytes even when Content-Length is absent or false.
    try {
      while (await Future.any([reader.moveNext(), cancelled])) {
        _checkCancelled(cancel);
        final chunk = reader.current;
        if (output.length + chunk.length > maxBytes) {
          throw const SourceException('Torrent metadata exceeds 8 MiB');
        }
        output.add(chunk);
      }
    } finally {
      await reader.cancel();
    }
    _checkCancelled(cancel);
    final bytes = output.takeBytes();
    if (bytes.isEmpty || bytes.first != 0x64 || bytes.last != 0x65) {
      throw const SourceException('Response is not a torrent dictionary');
    }
    // Native parsing and the expected hash check happen before engine.add
    // creates storage. HTTP success alone never establishes torrent identity.
    return bytes;
  }
}
