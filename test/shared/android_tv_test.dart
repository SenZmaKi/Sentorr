import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/shared/android_tv.dart';

void main() {
  const channel = MethodChannel('sentorr/device');

  Future<void> onAndroid(
    WidgetTester tester,
    Future<Object?> Function() answer,
    Future<void> Function() body,
  ) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      (_) => answer(),
    );
    addTearDown(() {
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        null,
      );
      isAndroidTv = false;
    });
    await body();
  }

  const android = TargetPlatformVariant({TargetPlatform.android});

  testWidgets('a television is known once settled', (tester) async {
    await onAndroid(tester, () async => true, () async {
      await settleAndroidTv();
      expect(isAndroidTv, isTrue);
    });
  }, variant: android);

  testWidgets('failing to tell leaves it a phone', (tester) async {
    await onAndroid(
      tester,
      () async => throw PlatformException(code: 'gone'),
      () async {
        await settleAndroidTv();
        expect(isAndroidTv, isFalse);
      },
    );
  }, variant: android);

  testWidgets('a slow answer holds nothing up, and still counts', (
    tester,
  ) async {
    final answer = Completer<bool>();
    await onAndroid(tester, () => answer.future, () async {
      var settled = false;
      unawaited(settleAndroidTv().then((_) => settled = true));
      await tester.pump(const Duration(milliseconds: 300));
      expect(settled, isFalse);
      await tester.pump(const Duration(milliseconds: 150));
      expect(settled, isTrue);
      expect(isAndroidTv, isFalse);
      answer.complete(true);
      await tester.pump();
      expect(isAndroidTv, isTrue);
    });
  }, variant: android);
}
