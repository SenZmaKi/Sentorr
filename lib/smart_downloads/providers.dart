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
  // Which copies run and whose they are, not how far along they are.
  ref.watch(
    copyingProvider.select(
      (all) =>
          [for (final c in all.values) '${c.entry.id}:${c.entry.origin.name}']
              .join(' '),
    ),
  );
  return reserveOf(
    entries: ref.watch(libraryProvider),
    copies: [for (final c in ref.read(copyingProvider).values) c.entry],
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
