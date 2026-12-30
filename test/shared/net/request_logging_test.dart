import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logging/logging.dart';
import 'package:sentorr/shared/net/interceptors/request_logging.dart';

void main() {
  test('a private path stays out of the log, its cause included', () async {
    final logger = Logger.detached('test');
    final lines = <String>[];
    logger.onRecord.listen((r) => lines.add(r.message));
    final dio = Dio()
      ..interceptors.addAll([
        RequestLoggingInterceptor(logger),
        InterceptorsWrapper(
          onRequest: (options, handler) => handler.reject(
            DioException(
              requestOptions: options,
              error: 'closed, uri = ${options.uri}',
              type: DioExceptionType.connectionError,
            ),
            true,
          ),
        ),
      ]);
    for (final private in [true, false]) {
      await expectLater(
        dio.get<void>(
          'https://example.com/typed',
          options: Options(extra: {privatePathKey: private}),
        ),
        throwsA(isA<DioException>()),
      );
    }
    expect(lines, hasLength(2));
    expect(lines.first, contains('example.com'));
    expect(lines.first, contains('connectionError'));
    expect(lines.first, isNot(contains('typed')));
    expect(lines.last, contains('/typed'));
  });
}
