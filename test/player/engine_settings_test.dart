import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sentorr/player/engine_settings.dart';
import 'package:sentorr/settings/models.dart';
import 'package:sentorr/app/services.dart';

void main() {
  test('an engine still closing can ask for settings', () {
    final container = ProviderContainer(
      overrides: [
        initialSettingsProvider.overrideWithValue(const AppSettings()),
      ],
    );
    final provider = Provider.autoDispose(settingsThroughClosing);
    final settings = container.read(provider);
    final before = settings();
    container.dispose();
    expect(settings(), before);
  });
}
