import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/settings/models.dart';

void main() {
  test('a saved buffer too big for the device is brought down', () {
    final read = StreamingSettings.fromJson(const {
      'playerForwardBufferMiB': 999999,
      'playerBackwardBufferMiB': 999999,
    });
    expect(read.playerForwardBufferMiB, StreamingSettings.maxForwardBufferMiB);
    expect(
      read.playerBackwardBufferMiB,
      StreamingSettings.maxBackwardBufferMiB,
    );
  });

  test('start in tray is off until chosen, and is kept', () {
    expect(WindowPreferences.fromJson(const {}).startInTray, isFalse);
    expect(
      WindowPreferences.fromJson(
        const WindowPreferences(startInTray: true).toJson(),
      ).startInTray,
      isTrue,
    );
  });
}
