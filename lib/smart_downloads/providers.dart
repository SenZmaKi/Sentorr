import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../downloads/manager.dart';
import '../following/notifier.dart';
import '../library/notifier.dart';
import '../watching/notifier.dart';
import 'models.dart';
import 'reserve.dart';

/// The reserve automatic downloads hold now.
final smartReserveProvider = Provider<Reserve>((ref) {
  final downloads = ref.watch(downloadsProvider).value ?? const [];
  return reserveOf(
    entries: ref.watch(libraryProvider),
    downloads: {for (final d in downloads) d.id: d},
    history: {for (final e in ref.watch(watchHistoryProvider)) e.id: e},
    followed: {for (final s in ref.watch(followedSeriesProvider)) s.id: s},
  );
});

final smartStatusProvider = NotifierProvider<SmartStatusNotifier, SmartStatus>(
  SmartStatusNotifier.new,
);

class SmartStatusNotifier extends Notifier<SmartStatus> {
  @override
  SmartStatus build() => SmartStatus.off;

  void set(SmartStatus status) => state = status;
}
