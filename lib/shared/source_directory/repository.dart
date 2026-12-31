import 'dart:convert';
import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../app/services.dart';
import '../../torrents/models.dart';
import '../persistence/json_file_store.dart';
import '../net/response_size_limit.dart';
import '../signed_envelope.dart';
import 'models.dart';

const sourceDirectoryUrl = String.fromEnvironment(
  'SOURCE_DIRECTORY_URL',
  defaultValue: 'https://senzmaki.github.io/Sentorr/source-directory.json',
);
final sourceDirectoryProvider =
    NotifierProvider<SourceDirectoryController, SourceDirectory>(
      SourceDirectoryController.new,
    );

/// Whether a refresh brought a new list, or why it could not look for one.
typedef DirectoryRefresh = ({bool changed, String? problem});

class SourceDirectoryController extends Notifier<SourceDirectory> {
  SourceDirectoryController({Future<SourceDirectory> Function(String)? decode})
    : _decode = decode ?? decodeDirectory;
  final Future<SourceDirectory> Function(String) _decode;
  Future<DirectoryRefresh>? _refresh;
  final _cancel = CancelToken();
  bool _disposed = false;
  @override
  SourceDirectory build() {
    ref.onDispose(() {
      _disposed = true;
      _cancel.cancel();
    });
    return SourceDirectory.defaults();
  }

  Future<void> initialize() async {
    final paths = ref.read(appPathsProvider);
    final store = JsonFileStore(paths.sourceDirectoryFile);
    try {
      final cached = await store.read();
      if (cached != null) state = await _decode(jsonEncode(cached));
    } catch (error) {
      Logger('sentorr.source_directory')
          .warning('Ignoring invalid cached directory', error);
    }
    // UI startup does not wait for the network; searches await this refresh.
    unawaited(refresh());
  }

  Future<DirectoryRefresh> refresh() =>
      _refresh ??= _fetch().whenComplete(() => _refresh = null);
  Future<void> waitForRefresh() async => await _refresh;
  String endpointFor(TorrentSourceId id) => state.endpoints[id]!;

  Future<DirectoryRefresh> _fetch() async {
    final paths = ref.read(appPathsProvider);
    try {
      final fetchState = JsonFileStore(paths.sourceDirectoryFetchStateFile);
      final previous = await fetchState.read();
      final response = await ref
          .read(networkClientProvider)
          .dio
          .get<String>(
            sourceDirectoryUrl,
            cancelToken: _cancel,
            options: Options(
              responseType: ResponseType.plain,
              extra: {maxResponseBytesKey: 1 << 20},
              headers: {
                'Cache-Control': 'no-cache',
                if (state.version > 0 &&
                    state.expiresAt.isAfter(DateTime.now().toUtc()) &&
                    previous?['eTag'] is String)
                  'If-None-Match': previous!['eTag'],
              },
              validateStatus: (status) => status == 200 || status == 304,
            ),
          );
      if (response.statusCode == 304) return (changed: false, problem: null);
      final directory = await _decode(response.data!);
      if (_disposed) return (changed: false, problem: null);
      // An expired cache loads as defaults, so the newest version seen is
      // also kept beside the ETag; an older signed copy stays rejected.
      final seen = previous?['version'];
      final floor = seen is int && seen > state.version ? seen : state.version;
      if (directory.version < floor) {
        throw const FormatException('Source directory rollback');
      }
      await JsonFileStore(paths.sourceDirectoryFile)
          .write(jsonDecode(response.data!) as Map<String, dynamic>);
      await fetchState.write({
        'eTag': response.headers.value('etag'),
        'version': directory.version,
      });
      final changed = directory.version != state.version;
      state = directory;
      return (changed: changed, problem: null);
    } catch (error) {
      Logger('sentorr.source_directory')
          .warning('Source refresh failed; retaining valid endpoints', error);
      return (
        changed: false,
        problem: switch (error) {
          DioException(response: final r?) =>
            'The list could not be fetched (${r.statusCode}).',
          DioException() => 'Could not reach the list. Check your connection.',
          _ => 'The list was not accepted. The last good one stays in use.',
        },
      );
    }
  }
}

Future<SourceDirectory> decodeDirectory(String envelope) async =>
    SourceDirectory.fromJson(
      await decodeSignedJsonEnvelope(
        envelope,
        publicKeyBase64: sourceDirectoryPublicKeyBase64,
      ),
    );
