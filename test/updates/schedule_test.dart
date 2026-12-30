import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/app/services.dart';
import 'package:sentorr/settings/models.dart';
import 'package:sentorr/shared/net/mobile_data.dart';
import 'package:sentorr/updates/problem.dart';
import 'package:sentorr/updates/schedule.dart';

void main() {
  test('a running app checks again once a day has passed', () {
    final now = DateTime(2026, 5, 2, 12);
    expect(updateCheckDue(null, now), isTrue);
    expect(
      updateCheckDue(now.subtract(const Duration(hours: 23)), now),
      isFalse,
    );
    expect(
      updateCheckDue(now.subtract(const Duration(hours: 24)), now),
      isTrue,
    );
  });

  for (final (kind, allowed, held) in [
    (ConnectivityResult.mobile, false, true),
    (ConnectivityResult.mobile, true, false),
    (ConnectivityResult.wifi, false, false),
  ]) {
    test('on ${kind.name}, allowed $allowed: held $held', () async {
      final c = ProviderContainer(
        overrides: [
          connectionKindsProvider.overrideWith((ref) => Stream.value([kind])),
          initialSettingsProvider.overrideWithValue(
            AppSettings(
              downloads: DownloadPreferences(automaticOnMobileData: allowed),
            ),
          ),
        ],
      );
      addTearDown(c.dispose);
      c.listen(updateDownloadHeldProvider, (_, _) {});
      await c.read(connectionKindsProvider.future);
      expect(c.read(updateDownloadHeldProvider), held);
    });
  }

  test('failures read as sentences, not exceptions', () {
    final request = RequestOptions(path: 'https://updates.example/feed');
    for (final error in <Object>[
      DioException(requestOptions: request),
      DioException(
        requestOptions: request,
        response: Response(requestOptions: request, statusCode: 503),
      ),
      const FileSystemException('No space', '/tmp/x'),
      const FormatException('bad digest'),
      Exception('anything'),
    ]) {
      final text = updateProblem(error);
      expect(text, isNot(contains('Exception')));
      expect(text, isNot(contains('/')));
      expect(text, endsWith('.'));
    }
  });
}
