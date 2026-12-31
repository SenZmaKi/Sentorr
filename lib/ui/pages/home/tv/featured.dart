import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../home/catalog_rows.dart';
import '../../../../home/downloaded.dart';
import '../../../../shared/net/online.dart';
import '../../../components/cards/card_parts.dart';
import 'billboard_info.dart';

/// A title the billboard features by itself; [pick] is its downloaded file
/// while offline.
class Featured {
  const Featured(this.info, [this.pick]);

  final BillboardInfo info;
  final OfflinePick? pick;
}

/// The top of the trending chart or, offline, what is downloaded.
final featuredProvider = Provider<AsyncValue<List<Featured>>>((ref) {
  if (!ref.watch(onlineProvider)) {
    return AsyncData([
      for (final pick in ref.watch(offlineSpotlightProvider))
        Featured(
          BillboardInfo.title(
            pick.show,
            lead: const MetaItem('Offline', icon: Icons.cloud_off_rounded),
          ),
          pick,
        ),
    ]);
  }
  final chart =
      ref.watch(catalogRowProvider(CatalogRow.trending)).value ?? const [];
  return ref
      .watch(featuredTitlesProvider)
      .whenData(
        (titles) => [
          for (final t in titles)
            Featured(
              BillboardInfo.title(
                t,
                lead: MetaItem(
                  // Its place in the whole chart, as the Trending row has it.
                  '#${chart.indexWhere((c) => c.id == t.id) + 1} this week',
                  icon: Icons.trending_up_rounded,
                ),
              ),
            ),
        ],
      );
});

/// The featured title now shown: the one the viewer is at, else the first.
final featuredNowProvider = Provider<Featured?>((ref) {
  final all = ref.watch(featuredProvider).value ?? const [];
  final kept = ref.watch(keptFeaturedProvider);
  return all.where((f) => f.info.id == kept?.info.id).firstOrNull ??
      // Off the chart since, but still in front of the viewer.
      (kept?.pick == null && ref.watch(onlineProvider) ? kept : null) ??
      all.firstOrNull;
});

/// Holds the featured title in place while the viewer is on its actions,
/// whatever loads meanwhile. It only changes when they ask for the next.
final keptFeaturedProvider = NotifierProvider<KeptFeatured, Featured?>(
  KeptFeatured.new,
);

class KeptFeatured extends Notifier<Featured?> {
  @override
  Featured? build() => null;

  List<Featured> get _all => ref.read(featuredProvider).value ?? const [];

  /// Keeps [now], what the billboard shows.
  void hold(Featured? now) => state = now;

  /// The viewer moved on: a title no longer featured may go.
  void release() {
    if (!_all.any((f) => f.info.id == state?.info.id)) state = null;
  }

  void nextAfter(Featured now) {
    final all = _all;
    if (all.isEmpty) return;
    state =
        all[(all.indexWhere((f) => f.info.id == now.info.id) + 1) % all.length];
  }
}
