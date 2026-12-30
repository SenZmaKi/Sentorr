import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../settings/notifier.dart';
import '../shared/net/mobile_data.dart';

/// Whether automatic update downloads wait for Wi-Fi, as episodes do.
final updateDownloadHeldProvider = Provider<bool>(
  (ref) =>
      ref.watch(onMobileDataProvider) &&
      !ref.watch(
        settingsProvider.select((s) => s.downloads.automaticOnMobileData),
      ),
);

/// Whether a running app should look for updates again.
bool updateCheckDue(DateTime? last, DateTime now) =>
    last == null || now.difference(last) >= const Duration(days: 1);
