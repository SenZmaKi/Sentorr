import 'dart:io';

import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:pub_semver/pub_semver.dart';
import 'package:sentorr/shared/persistence/app_paths.dart';
import 'package:sentorr/updates/update_repository.dart';
import 'package:sentorr/updates/models.dart';
import 'package:sentorr/updates/transfer.dart';
import 'package:test/test.dart';

void main() {
  test('artifact verification rejects wrong size and altered bytes', () async {
    final directory = await Directory.systemTemp.createTemp(
      'sentorr-update-test-',
    );
    addTearDown(() => directory.delete(recursive: true));
    final file = File('${directory.path}/update.apk');
    final bytes = [1, 2, 3, 4];
    await file.writeAsBytes(bytes);
    final artifact = UpdateArtifact(
      platform: 'android',
      architecture: 'arm64',
      url: Uri.parse(
        'https://github.com/SenZmaKi/Sentorr/releases/download/v1.0.0/update.apk',
      ),
      fileName: 'update.apk',
      sizeBytes: 4,
      sha256: sha256.convert(bytes).toString(),
    );
    await verifyArtifact(file, artifact);
    await file.writeAsBytes([1, 2, 3]);
    await expectLater(verifyArtifact(file, artifact), throwsFormatException);
    await file.writeAsBytes([1, 2, 3, 5]);
    await expectLater(verifyArtifact(file, artifact), throwsFormatException);
  });
  test('an oversized download fails instead of looking cancelled', () async {
    final (transfer, artifact, repository) = await _transfer(
      List.filled(64, 7),
      [1, 2, 3, 4],
    );
    final cancel = CancelToken();
    await expectLater(
      transfer.download(
        _release(artifact),
        artifact,
        cancelToken: cancel,
        onProgress: (_, _) {},
      ),
      throwsFormatException,
    );
    expect(cancel.isCancelled, isFalse);
    expect(await repository.artifactFile(artifact).exists(), isFalse);
  });

  test('a download that fails verification leaves no partial file', () async {
    final (transfer, artifact, repository) = await _transfer(
      [1, 2, 3, 5],
      [1, 2, 3, 4],
    );
    await expectLater(
      transfer.download(
        _release(artifact),
        artifact,
        cancelToken: CancelToken(),
        onProgress: (_, _) {},
      ),
      throwsFormatException,
    );
    expect(await repository.partialArtifactFile(artifact).exists(), isFalse);
  });

  test('a verified download lands at the artifact path', () async {
    final (transfer, artifact, repository) = await _transfer(
      [1, 2, 3, 4],
      [1, 2, 3, 4],
    );
    final file = await transfer.download(
      _release(artifact),
      artifact,
      cancelToken: CancelToken(),
      onProgress: (_, _) {},
    );
    expect(file.path, repository.artifactFile(artifact).path);
  });

  test(
    'large updates use parallel ranges and assemble the signed bytes',
    () async {
      final size = 16 * 1024 * 1024;
      final bytes = Uint8List(size);
      for (var i = 0; i < size; i++) {
        bytes[i] = (i ~/ 1024) % 251;
      }
      final adapter = _Ranges(bytes);
      final (transfer, artifact, repository) = await _transfer(
        bytes,
        bytes,
        adapter: adapter,
      );
      final progress = <int>[];
      final file = await transfer.download(
        _release(artifact),
        artifact,
        cancelToken: CancelToken(),
        onProgress: (n, _) => progress.add(n),
      );
      expect(
        adapter.requests,
        containsAll([
          'bytes=0-1',
          'bytes=0-${size ~/ 2 - 1}',
          'bytes=${size ~/ 2}-${size - 1}',
        ]),
      );
      expect(await file.length(), size);
      expect(progress.last, size);
      expect(await repository.partialArtifactFile(artifact).exists(), isFalse);
    },
  );

  test('interrupted range retries from its last written byte', () async {
    final bytes = Uint8List.fromList(List.generate(64, (i) => i));
    final adapter = _Ranges(bytes)..interrupt = true;
    final (transfer, artifact, _) = await _transfer(
      bytes,
      bytes,
      adapter: adapter,
    );
    await transfer.download(
      _release(artifact),
      artifact,
      cancelToken: CancelToken(),
      onProgress: (_, _) {},
    );
    expect(adapter.requests, ['bytes=0-1', 'bytes=0-63', 'bytes=32-63']);
  });

  test('failed update resumes saved ranges on a later attempt', () async {
    final bytes = Uint8List.fromList(List.generate(64, (i) => i));
    final adapter = _Ranges(bytes)
      ..interrupt = true
      ..fail = true;
    final (transfer, artifact, repository) = await _transfer(
      bytes,
      bytes,
      adapter: adapter,
    );
    await expectLater(
      transfer.download(
        _release(artifact),
        artifact,
        cancelToken: CancelToken(),
        onProgress: (_, _) {},
      ),
      throwsA(isA<DioException>()),
    );
    expect(await repository.artifactFile(artifact).exists(), isFalse);
    adapter.fail = false;
    adapter.requests.clear();
    final file = await transfer.download(
      _release(artifact),
      artifact,
      cancelToken: CancelToken(),
      onProgress: (_, _) {},
    );
    expect(adapter.requests, ['bytes=0-1', 'bytes=32-63']);
    expect(await file.readAsBytes(), bytes);
  });

  test(
    'user cancellation leaves resumable bytes and no published artifact',
    () async {
      final bytes = Uint8List.fromList(List.generate(64, (i) => i));
      final adapter = _Ranges(bytes)..interrupt = true;
      final (transfer, artifact, repository) = await _transfer(
        bytes,
        bytes,
        adapter: adapter,
      );
      final cancel = CancelToken();
      adapter.delayFirstChunk = true;
      await expectLater(
        transfer.download(
          _release(artifact),
          artifact,
          cancelToken: cancel,
          onProgress: (received, _) {
            if (received > 0) cancel.cancel('User cancelled');
          },
        ),
        throwsA(
          isA<DioException>().having(
            (error) => error.type,
            'type',
            DioExceptionType.cancel,
          ),
        ),
      );
      expect(await repository.artifactFile(artifact).exists(), isFalse);
      adapter.requests.clear();
      final file = await transfer.download(
        _release(artifact),
        artifact,
        cancelToken: CancelToken(),
        onProgress: (_, _) {},
      );
      expect(adapter.requests, ['bytes=0-1', 'bytes=32-63']);
      expect(await file.readAsBytes(), bytes);
    },
  );

  test('invalid content range never publishes an artifact', () async {
    final bytes = Uint8List.fromList(List.generate(64, (i) => i));
    final adapter = _Ranges(bytes)..invalidRange = true;
    final (transfer, artifact, repository) = await _transfer(
      bytes,
      bytes,
      adapter: adapter,
    );
    await expectLater(
      transfer.download(
        _release(artifact),
        artifact,
        cancelToken: CancelToken(),
        onProgress: (_, _) {},
      ),
      throwsFormatException,
    );
    expect(await repository.artifactFile(artifact).exists(), isFalse);
  });

  test('signed artifact metadata cannot escape its download directory', () {
    for (final name in ['../app.apk', r'..\app.apk']) {
      expect(
        () => UpdateArtifact.fromJson({
          'platform': 'android',
          'architecture': 'arm64',
          'url': 'https://github.com/file.apk',
          'fileName': name,
          'sizeBytes': 1,
          'sha256': 'a' * 64,
        }),
        throwsFormatException,
      );
    }
  });
}

class _Bytes implements HttpClientAdapter {
  _Bytes(this.bytes);
  final List<int> bytes;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => ResponseBody(
    Stream.fromIterable([
      for (final b in bytes) Uint8List.fromList([b]),
    ]),
    200,
  );

  @override
  void close({bool force = false}) {}
}

Future<(UpdateTransfer, UpdateArtifact, UpdateRepository)> _transfer(
  List<int> served,
  List<int> signed, {
  HttpClientAdapter? adapter,
}) async {
  final root = await Directory.systemTemp.createTemp('sentorr-transfer-');
  addTearDown(() => root.delete(recursive: true));
  final paths = await AppPaths.initialize(rootDirectory: root);
  final repository = UpdateRepository(paths: paths);
  final artifact = UpdateArtifact(
    platform: 'android',
    architecture: 'arm64',
    url: Uri.parse('https://github.com/SenZmaKi/Sentorr/update.apk'),
    fileName: 'update.apk',
    sizeBytes: signed.length,
    sha256: sha256.convert(signed).toString(),
  );
  final dio = Dio()..httpClientAdapter = adapter ?? _Bytes(served);
  addTearDown(dio.close);
  return (UpdateTransfer(dio, repository), artifact, repository);
}

AppRelease _release(UpdateArtifact artifact) => AppRelease(
  version: Version.parse('9.0.0'),
  build: 1,
  channel: 'stable',
  mandatory: false,
  notes: '',
  artifacts: [artifact],
);

class _Ranges implements HttpClientAdapter {
  _Ranges(this.bytes);
  final Uint8List bytes;
  final requests = <String>[];
  bool interrupt = false;
  bool fail = false;
  bool invalidRange = false;
  bool delayFirstChunk = false;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    expect(options.responseType, ResponseType.stream);
    final range = options.headers['Range'] as String;
    requests.add(range);
    final [start, end] = range.substring(6).split('-').map(int.parse).toList();
    final probe = start == 0 && end == 1;
    if (fail && !probe && !interrupt) {
      throw DioException(
        requestOptions: options,
        type: DioExceptionType.connectionError,
      );
    }
    final data = Uint8List.sublistView(bytes, start, end + 1);
    final response = !probe && interrupt
        ? _interrupted(data)
        : Stream.value(data);
    if (!probe) interrupt = false;
    return ResponseBody(
      response,
      206,
      headers: {
        'content-range': [
          'bytes ${invalidRange && !probe ? start + 1 : start}-$end/${bytes.length}',
        ],
        'content-length': ['${data.length}'],
      },
    );
  }

  Stream<Uint8List> _interrupted(Uint8List data) async* {
    if (delayFirstChunk) {
      await Future<void>.delayed(const Duration(milliseconds: 150));
    }
    yield Uint8List.sublistView(data, 0, data.length ~/ 2);
    throw const SocketException('Connection dropped');
  }

  @override
  void close({bool force = false}) {}
}
